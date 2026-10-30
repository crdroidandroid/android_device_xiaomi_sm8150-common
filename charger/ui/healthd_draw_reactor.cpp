/*
 * Copyright (C) 2026 ergdevops
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "healthd_draw_reactor.h"

#include <math.h>
#include <string.h>
#include <time.h>

#include <algorithm>

#include <android-base/file.h>
#include <android-base/stringprintf.h>
#include <android-base/strings.h>
#include <batteryservice/BatteryService.h>
#include <cutils/klog.h>

#define LOGE(x...) KLOG_ERROR("charger", x);
#define LOGW(x...) KLOG_WARNING("charger", x);
#define LOGV(x...) KLOG_DEBUG("charger", x);

using android::base::StringPrintf;

namespace {

constexpr float kPi = 3.14159265358979f;
constexpr float kTwoPi = 2 * kPi;

// Everything below is laid out in design px: the design is 390 px wide and the
// reactor is a 300 px square, so it is scaled by screen_width / 390.
constexpr float kDesignWidth = 390;
constexpr float kDisc = 300;
constexpr float kGap = 30;

constexpr int64_t kReadIntervalMs = 1000;

// Per speed tier (trickle < 7 W, charging < 15 W, turbo): every duration of the
// design is multiplied by kSpeed, and the core and particle count grow.
constexpr float kSpeed[] = {1.8f, 1.0f, 0.55f};
constexpr float kCoreSize[] = {100, 120, 144};
constexpr int kParticles[] = {2, 4, 7};
constexpr const char* kModes[] = {"TRICKLE", "CHARGING", "TURBO"};
#ifndef REACTOR_USB_PSY
#define REACTOR_USB_PSY "/sys/class/power_supply/usb/"
#endif
constexpr const char* kUsb = REACTOR_USB_PSY;

inline float clamp01(float v) {
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

inline float wrap(float a, float period) {
    a = fmodf(a, period);
    return a < 0 ? a + period : a;
}

// CSS ease-in, cubic-bezier(0.42, 0, 1, 1), close enough for motion.
inline float ease_in(float p) {
    return powf(clamp01(p), 1.7f);
}

int64_t now_ms() {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000LL + ts.tv_nsec / 1000000;
}

bool read_sysfs(const std::string& name, std::string* out) {
    if (!android::base::ReadFileToString(kUsb + name, out)) return false;
    *out = android::base::Trim(*out);
    return true;
}

long read_sysfs_long(const std::string& name) {
    std::string s;
    return read_sysfs(name, &s) ? strtol(s.c_str(), nullptr, 10) : 0;
}

// Coverage of a dashed circle stroke: radius R, width w, dash pattern (on, off,
// on, off, ...) of total length `total` along the circumference, starting at
// angle rot. theta and rot are both in [0, 2pi).
inline float dashed_ring(float r, float theta, float R, float w, const float* dash, int n,
                         float total, float rot, float scale) {
    float cov_r = clamp01((w / 2 - fabsf(r - R)) * scale + 0.5f);
    if (cov_r <= 0) return 0;

    float a = theta - rot;
    if (a < 0) a += kTwoPi;
    float s = a * R;
    float pos = s - floorf(s / total) * total;

    float acc = 0;
    for (int i = 0; i < n; i++) {
        if (pos < acc + dash[i]) {
            float edge = std::min(pos - acc, acc + dash[i] - pos) * scale;
            float cov = (i % 2 == 0) ? clamp01(0.5f + edge) : clamp01(0.5f - edge);
            return cov * cov_r;
        }
        acc += dash[i];
    }
    return 0;
}

}  // namespace

// Charger type -> label and colours. PD amber, QC3 cyan, QC2 lime,
// standard (DCP) mint, USB port silver.
const ReactorDraw::Theme ReactorDraw::kThemes[NUM_TYPES] = {
        {"USB POWER DELIVERY", {255, 176, 32}, {255, 77, 26}, {28, 16, 4}},
        {"QUICK CHARGE 3.0", {34, 230, 255}, {91, 108, 255}, {4, 22, 28}},
        {"QUICK CHARGE 2.0", {198, 255, 61}, {46, 189, 89}, {14, 23, 4}},
        {"STANDARD CHARGER", {0, 245, 160}, {0, 168, 107}, {3, 23, 15}},
        {"USB PORT", {201, 214, 229}, {90, 107, 128}, {12, 17, 24}},
};

ReactorDraw::ReactorDraw(animation* anim) : HealthdDraw(anim), format_(gr_pixel_format()) {
    scale_ = screen_width_ / kDesignWidth;
    disc_size_ = static_cast<int>(kDisc * scale_);

    // The fonts live next to the animation strip.
    std::string dir = anim->animation_file.substr(0, anim->animation_file.rfind('/') + 1);
    struct {
        const char* name;
        GRFont** font;
    } fonts[] = {
            {"reactor_level", &font_level_}, {"reactor_watts", &font_watts_},
            {"reactor_unit", &font_unit_},   {"reactor_mono", &font_mono_},
            {"reactor_tiny", &font_tiny_},
    };
    for (auto& f : fonts) {
        std::string path = dir + f.name + ".png";
        if (gr_init_font(path.c_str(), f.font) < 0) {
            LOGE("reactor: could not load %s\n", path.c_str());
            *f.font = nullptr;
        }
    }

    // Vertical layout: labels, reactor, watts block, separated by kGap.
    int mono_h = font_mono_ ? font_mono_->char_height : 0;
    int tiny_h = font_tiny_ ? font_tiny_->char_height : 0;
    int watts_h = font_watts_ ? font_watts_->char_height : 0;
    int gap = static_cast<int>(kGap * scale_);
    int labels_h = 2 * mono_h;
    int watts_block_h = tiny_h + watts_h + mono_h;
    int total = labels_h + gap + disc_size_ + gap + watts_block_h;
    top_y_ = std::max(0, (screen_height_ - total) / 2);
    disc_x_ = (screen_width_ - disc_size_) / 2;
    disc_y_ = top_y_ + labels_h + gap;

    disc_ = GRSurface::Create(disc_size_, disc_size_, disc_size_ * 4, 4);
    background_ = GRSurface::Create(screen_width_, screen_height_, screen_width_ * 4, 4);

    radius_.resize(disc_size_ * disc_size_);
    angle_.resize(disc_size_ * disc_size_);
    for (int y = 0; y < disc_size_; y++) {
        for (int x = 0; x < disc_size_; x++) {
            float dx = (x + 0.5f) / scale_ - kDisc / 2;
            float dy = (y + 0.5f) / scale_ - kDisc / 2;
            radius_[y * disc_size_ + x] = sqrtf(dx * dx + dy * dy);
            angle_[y * disc_size_ + x] = wrap(atan2f(dy, dx), kTwoPi);
        }
    }

    start_ms_ = now_ms();
}

uint32_t ReactorDraw::Pack(const Rgb& c) const {
    uint32_t r = std::clamp(static_cast<int>(c.r + 0.5f), 0, 255);
    uint32_t g = std::clamp(static_cast<int>(c.g + 0.5f), 0, 255);
    uint32_t b = std::clamp(static_cast<int>(c.b + 0.5f), 0, 255);
    // Same byte order as gr_color().
    if (format_ == PixelFormat::ARGB || format_ == PixelFormat::BGRA ||
        format_ == PixelFormat::BGRX) {
        return (0xffu << 24) | (r << 16) | (g << 8) | b;
    } else if (format_ == PixelFormat::RGBA) {
        return (b << 24) | (g << 16) | (r << 8) | 0xffu;
    }
    return (0xffu << 24) | (b << 16) | (g << 8) | r;
}

ReactorDraw::Rgb ReactorDraw::Unpack(uint32_t px) const {
    if (format_ == PixelFormat::ARGB || format_ == PixelFormat::BGRA ||
        format_ == PixelFormat::BGRX) {
        return {float((px >> 16) & 0xff), float((px >> 8) & 0xff), float(px & 0xff)};
    } else if (format_ == PixelFormat::RGBA) {
        return {float((px >> 8) & 0xff), float((px >> 16) & 0xff), float((px >> 24) & 0xff)};
    }
    return {float(px & 0xff), float((px >> 8) & 0xff), float((px >> 16) & 0xff)};
}

void ReactorDraw::ReadPowerSupply(int64_t now) {
    if (now < next_read_ms_) return;
    next_read_ms_ = now + kReadIntervalMs;

    std::string real_type;
    read_sysfs("real_type", &real_type);
    bool pd = read_sysfs_long("pd_active") > 0 || android::base::StartsWith(real_type, "USB_PD");
    // A PD source that only offers 5 V (a PC's Type-C port) is shown as a USB
    // port; PD means a contract above 5 V.
    bool pd_boost = read_sysfs_long("voltage_max") > 5500000;
    if (pd && pd_boost) {
        type_ = PD;
    } else if (pd) {
        type_ = USB;
    } else if (android::base::StartsWith(real_type, "USB_HVDCP_3")) {
        type_ = QC3;
    } else if (real_type == "USB_HVDCP") {
        type_ = QC2;
    } else if (real_type == "USB" || real_type == "USB_CDP") {
        type_ = USB;
    } else {
        type_ = STANDARD;
    }

    float v = read_sysfs_long("voltage_now") / 1e6f;
    float i = fabsf(read_sysfs_long("current_now") / 1e6f);
    float w = v * i;
    if (watts_ == 0) {
        watts_ = w, volts_ = v, amps_ = i;
    } else {
        watts_ = 0.6f * watts_ + 0.4f * w;
        volts_ = 0.6f * volts_ + 0.4f * v;
        amps_ = 0.6f * amps_ + 0.4f * i;
    }
}

void ReactorDraw::BuildBackground() {
    if (background_type_ == type_ || !background_) return;
    background_type_ = type_;

    // radial-gradient(circle at 50% 42%, tint 0%, black 60%), farthest-corner.
    const Rgb& tint = kThemes[type_].tint;
    float cx = screen_width_ / 2.0f, cy = screen_height_ * 0.42f;
    float far = sqrtf(cx * cx + std::max(cy, screen_height_ - cy) * std::max(cy, screen_height_ - cy));
    float radius = 0.6f * far;
    uint32_t* px = reinterpret_cast<uint32_t*>(background_->data());
    for (int y = 0; y < screen_height_; y++) {
        for (int x = 0; x < screen_width_; x++) {
            float d = sqrtf((x - cx) * (x - cx) + (y - cy) * (y - cy));
            float k = 1 - clamp01(d / radius);
            *px++ = Pack({tint.r * k, tint.g * k, tint.b * k});
        }
    }
}

int ReactorDraw::Tier() const {
    return watts_ >= 15 ? 2 : (watts_ >= 7 ? 1 : 0);
}

void ReactorDraw::BuildBase(int level) {
    if (base_level_ == level && base_type_ == type_) return;
    base_level_ = level;
    base_type_ = type_;

    const Theme& th = kThemes[type_];
    const Rgb kTrack = {16, 35, 42};
    float frac = clamp01(level / 100.0f);
    float arc_end = frac * kTwoPi;
    // Ends of the level arc (it starts at 12 o'clock and runs clockwise).
    float cap0x = 0, cap0y = -96;
    float cap1x = 96 * sinf(arc_end), cap1y = -96 * cosf(arc_end);

    const uint32_t* bg = reinterpret_cast<const uint32_t*>(background_->data());
    base_.resize(disc_size_ * disc_size_);
    for (int y = 0; y < disc_size_; y++) {
        const uint32_t* bg_row = bg + (disc_y_ + y) * screen_width_ + disc_x_;
        float dy = (y + 0.5f) / scale_ - kDisc / 2;
        for (int x = 0; x < disc_size_; x++) {
            int i = y * disc_size_ + x;
            float r = radius_[i];
            if (r <= 90 || r >= 102) {
                base_[i] = bg_row[x];
                continue;
            }
            float dx = (x + 0.5f) / scale_ - kDisc / 2;
            Rgb c = Unpack(bg_row[x]);
            float cov = clamp01((4 - fabsf(r - 96)) * scale_ + 0.5f);
            c.r += (kTrack.r - c.r) * cov;
            c.g += (kTrack.g - c.g) * cov;
            c.b += (kTrack.b - c.b) * cov;
            if (frac > 0) {
                float from_top = wrap(angle_[i] + kPi / 2, kTwoPi);
                float arc = from_top <= arc_end ? cov : 0;
                float d = std::min(hypotf(dx - cap0x, dy - cap0y), hypotf(dx - cap1x, dy - cap1y));
                arc = std::max(arc, clamp01((4 - d) * scale_ + 0.5f));
                // Gradient from bottom-left (second accent) to top-right (accent).
                float g = clamp01(((dx + 96) / 192 + (1 - (dy + 96) / 192)) / 2);
                c.r += (th.b.r + (th.a.r - th.b.r) * g - c.r) * arc;
                c.g += (th.b.g + (th.a.g - th.b.g) * g - c.g) * arc;
                c.b += (th.b.b + (th.a.b - th.b.b) * g - c.b) * arc;
            }
            base_[i] = Pack(c);
        }
    }
}

void ReactorDraw::BuildLevelMasks(int level) {
    if (mask_level_ == level || !font_level_ || !font_unit_) return;
    mask_level_ = level;

    // text-shadow: 0 0 18px accent, approximated by three box blurs.
    int blur = std::max(1, static_cast<int>(9 * scale_));
    int pad = 3 * blur;
    std::string num = StringPrintf("%d", level);
    int digits_w = static_cast<int>(num.size()) * font_level_->char_width;
    int text_w = digits_w + font_unit_->char_width;
    int text_h = font_level_->char_height;
    mask_w_ = std::min(disc_size_, text_w + 2 * pad);
    mask_h_ = std::min(disc_size_, text_h + 2 * pad);
    mask_x_ = (disc_size_ - mask_w_) / 2;
    mask_y_ = (disc_size_ - mask_h_) / 2;
    int tx = (mask_w_ - text_w) / 2, ty = (mask_h_ - text_h) / 2;

    digits_mask_.assign(mask_w_ * mask_h_, 0);
    unit_mask_.assign(mask_w_ * mask_h_, 0);
    auto stamp = [this](std::vector<uint8_t>* mask, const GRFont* font, char c, int x0, int y0) {
        const GRSurface* tex = font->texture;
        int col = (c - 32) * font->char_width;
        for (int y = 0; y < font->char_height; y++) {
            int my = y0 + y;
            if (my < 0 || my >= mask_h_) continue;
            const uint8_t* src = tex->data() + y * tex->row_bytes + col;
            for (int x = 0; x < font->char_width; x++) {
                int mx = x0 + x;
                if (mx < 0 || mx >= mask_w_) continue;
                (*mask)[my * mask_w_ + mx] = std::max((*mask)[my * mask_w_ + mx], src[x]);
            }
        }
    };
    for (size_t k = 0; k < num.size(); k++) {
        stamp(&digits_mask_, font_level_, num[k], tx + static_cast<int>(k) * font_level_->char_width,
              ty);
    }
    stamp(&unit_mask_, font_unit_, '%', tx + digits_w,
          ty + text_h - font_unit_->char_height - static_cast<int>(4 * scale_));

    // Glow: the text's shape, blurred.
    std::vector<float> a(mask_w_ * mask_h_), b(mask_w_ * mask_h_);
    for (size_t k = 0; k < a.size(); k++) a[k] = std::max(digits_mask_[k], unit_mask_[k]) / 255.0f;
    auto box = [blur](const std::vector<float>& in, std::vector<float>* out, int n, int stride,
                      int count, int step) {
        for (int line = 0; line < count; line++) {
            const float* src = &in[line * step];
            float* dst = &(*out)[line * step];
            float sum = 0;
            int w = 2 * blur + 1;
            for (int k = -blur; k <= blur; k++) sum += src[std::clamp(k, 0, n - 1) * stride];
            for (int k = 0; k < n; k++) {
                dst[k * stride] = sum / w;
                sum += src[std::min(k + blur + 1, n - 1) * stride] -
                       src[std::max(k - blur, 0) * stride];
            }
        }
    };
    for (int pass = 0; pass < 3; pass++) {
        box(a, &b, mask_w_, 1, mask_h_, mask_w_);  // rows
        box(b, &a, mask_h_, mask_w_, mask_w_, 1);  // columns
    }
    glow_mask_.resize(a.size());
    for (size_t k = 0; k < a.size(); k++) {
        glow_mask_[k] = static_cast<uint8_t>(255 * clamp01(a[k] * 1.6f));
    }
}

void ReactorDraw::RenderDisc(float tau, int level) {
    const Theme& th = kThemes[type_];
    BuildBase(level);
    BuildLevelMasks(level);

    // tau is design time: outer ring 18 s a turn, inner 9 s, sweep 3 s, core 1.6 s.
    float rot_outer = wrap(kTwoPi * tau / 18, kTwoPi);
    float rot_inner = wrap(-kTwoPi * tau / 9, kTwoPi);
    float rot_sweep = wrap(kTwoPi * tau / 3, kTwoPi);
    float sweep_cos = cosf(rot_sweep), sweep_sin = sinf(rot_sweep);

    // Core: white centre into the accent, fading out at 72%, pulsing. It only
    // depends on the radius, so it is tabulated per quarter design px.
    float core_k = 0.5f - 0.5f * cosf(kTwoPi * tau / 1.6f);
    float core_r = kCoreSize[Tier()] * (0.9f + 0.18f * core_k) / 2;
    float core_alpha = 0.7f + 0.3f * core_k;
    float core_far = core_r * 1.41421356f;
    const Rgb kWhite = {255, 255, 255};
    Rgb core_col[4 * 80 + 2];
    float core_a[4 * 80 + 2];
    int core_n = std::min(static_cast<int>(core_r * 4) + 1, 4 * 80 + 1);
    for (int k = 0; k <= core_n; k++) {
        float u = k / 4.0f / core_far;
        if (u < 0.3f) {
            float m = u / 0.3f;
            core_col[k] = {kWhite.r + (th.a.r - kWhite.r) * m, kWhite.g + (th.a.g - kWhite.g) * m,
                           kWhite.b + (th.a.b - kWhite.b) * m};
            core_a[k] = core_alpha;
        } else {
            core_col[k] = th.a;
            core_a[k] = u < 0.72f ? core_alpha * (1 - (u - 0.3f) / 0.42f) : 0;
        }
    }

    static const float kDashOuter1[] = {2, 6};
    static const float kDashOuter2[] = {40, 14, 6, 14};
    static const float kDashInner[] = {70, 30};
    const Rgb kGlyph = {255, 255, 255};

    uint32_t* out = reinterpret_cast<uint32_t*>(disc_->data());
    float inv_scale = 1 / scale_;

    for (int y = 0; y < disc_size_; y++) {
        const uint32_t* base_row = &base_[y * disc_size_];
        uint32_t* out_row = out + y * disc_size_;
        const float* r_row = &radius_[y * disc_size_];
        const float* a_row = &angle_[y * disc_size_];
        float dy = (y + 0.5f) * inv_scale - kDisc / 2;
        int my = y - mask_y_;
        bool mask_row = my >= 0 && my < mask_h_ && !glow_mask_.empty();
        // Only the span inside r 145 can change; the rest of the row is the base.
        float half = 145 * 145 - dy * dy;
        int span = half > 0 ? static_cast<int>(sqrtf(half) * scale_) + 2 : 0;
        int x0 = std::max(0, disc_size_ / 2 - span), x1 = std::min(disc_size_, disc_size_ / 2 + span);
        memcpy(out_row, base_row, x0 * sizeof(uint32_t));
        memcpy(out_row + x1, base_row + x1, (disc_size_ - x1) * sizeof(uint32_t));
        for (int x = x0; x < x1; x++) {
            float r = r_row[x];
            float dx = (x + 0.5f) * inv_scale - kDisc / 2;

            // Which layers can touch this pixel; most pixels take none and are copied.
            bool outer = r > 129 && r < 145;
            bool inner = r > 110 && r < 118;
            bool core = r < core_r;
            int mx = x - mask_x_;
            bool text = mask_row && mx >= 0 && mx < mask_w_;
            // Sweep: a 45 degree wedge to r 132, in the frame rotated by rot_sweep;
            // lx, ly are the pixel in that frame, the wedge spans -90..-45 degrees.
            float lx = dx * sweep_cos + dy * sweep_sin;
            float ly = dy * sweep_cos - dx * sweep_sin;
            bool sweep = r <= 132 && lx >= 0 && ly < 0 && -ly >= lx;
            if (!(outer || inner || core || sweep || text)) {
                out_row[x] = base_row[x];
                continue;
            }

            float th_a = a_row[x];
            Rgb c = Unpack(base_row[x]);
            auto blend = [&c](const Rgb& col, float a) {
                if (a <= 0) return;
                c.r += (col.r - c.r) * a;
                c.g += (col.g - c.g) * a;
                c.b += (col.b - c.b) * a;
            };

            // Outer rings, clockwise.
            if (outer) {
                blend(th.a, 0.35f * dashed_ring(r, th_a, 142, 1, kDashOuter1, 2, 8, rot_outer,
                                                scale_));
                blend(th.a, 0.6f * dashed_ring(r, th_a, 132, 2, kDashOuter2, 4, 74, rot_outer,
                                               scale_));
            }
            // Inner ring, counter-clockwise.
            if (inner) {
                blend(th.b, 0.85f * dashed_ring(r, th_a, 114, 5, kDashInner, 2, 100, rot_inner,
                                                scale_));
            }
            // The sweep fades in towards its leading edge.
            if (sweep) blend(th.a, 0.55f * clamp01(lx / 93));
            if (core) {
                int k = static_cast<int>(r * 4);
                blend(core_col[k], core_a[k]);
            }
            // The level number with its glow.
            if (text) {
                int m = my * mask_w_ + mx;
                blend(th.a, glow_mask_[m] / 255.0f);
                blend(th.a, unit_mask_[m] / 255.0f);
                blend(kGlyph, digits_mask_[m] / 255.0f);
            }
            out_row[x] = Pack(c);
        }
    }
}

void ReactorDraw::DrawParticles(float tau) {
    const Theme& th = kThemes[type_];
    int count = kParticles[Tier()];
    static const float kDirs[7][2] = {{-120, -40}, {110, -80}, {90, 110}, {-100, 100},
                                      {0, -130},   {130, 20},  {-130, 10}};
    const Rgb kWhite = {255, 255, 255};
    uint32_t* out = reinterpret_cast<uint32_t*>(disc_->data());

    for (int n = 0; n < count; n++) {
        float size = n % 3 == 0 ? 8 : (n % 3 == 1 ? 6 : 5);
        const Rgb& col = n % 2 ? th.a : (n % 3 == 2 ? th.b : kWhite);
        float p = wrap(tau - n * 0.45f, 2.4f) / 2.4f;
        float e = ease_in(p);
        float alpha = p < 0.25f ? ease_in(p / 0.25f) : 1 - ease_in((p - 0.25f) / 0.75f);
        float rad = size / 2 * (1 - 0.8f * e) * scale_;
        float cx = (kDisc / 2 + size / 2 - 4 + kDirs[n][0] * (1 - e)) * scale_;
        float cy = (kDisc / 2 + size / 2 - 4 + kDirs[n][1] * (1 - e)) * scale_;
        int x0 = std::max(0, static_cast<int>(cx - rad - 1));
        int x1 = std::min(disc_size_ - 1, static_cast<int>(cx + rad + 1));
        int y0 = std::max(0, static_cast<int>(cy - rad - 1));
        int y1 = std::min(disc_size_ - 1, static_cast<int>(cy + rad + 1));
        for (int y = y0; y <= y1; y++) {
            for (int x = x0; x <= x1; x++) {
                float d = hypotf(x + 0.5f - cx, y + 0.5f - cy);
                float a = alpha * clamp01(rad - d + 0.5f);
                if (a <= 0) continue;
                uint32_t& px = out[y * disc_size_ + x];
                Rgb c = Unpack(px);
                px = Pack({c.r + (col.r - c.r) * a, c.g + (col.g - c.g) * a,
                           c.b + (col.b - c.b) * a});
            }
        }
    }
}

int ReactorDraw::TextWidth(const GRFont* font, const std::string& s, int spacing) const {
    if (!font || s.empty()) return 0;
    int n = static_cast<int>(s.size());
    return n * font->char_width + (n - 1) * spacing;
}

void ReactorDraw::Text(const GRFont* font, int x, int y, const std::string& s, int spacing,
                       bool bold) {
    if (!font) return;
    char ch[2] = {0, 0};
    for (char c : s) {
        ch[0] = c;
        gr_text(font, x, y, ch, bold);
        x += font->char_width + spacing;
    }
}

void ReactorDraw::TextCentered(const GRFont* font, int y, const std::string& s, int spacing,
                               bool bold) {
    Text(font, (screen_width_ - TextWidth(font, s, spacing)) / 2, y, s, spacing, bold);
}

void ReactorDraw::DrawText(const animation* anim, float t) {
    const Theme& th = kThemes[type_];
    auto rgb = [](const Rgb& c, float a) {
        gr_color(static_cast<unsigned char>(c.r), static_cast<unsigned char>(c.g),
                 static_cast<unsigned char>(c.b), static_cast<unsigned char>(255 * clamp01(a)));
    };
    int mono_h = font_mono_ ? font_mono_->char_height : 0;
    int s4 = static_cast<int>(4 * scale_), s3 = static_cast<int>(3 * scale_),
        s2 = static_cast<int>(2 * scale_);

    // Charger type, with a faint neon flicker every 4 s.
    float f = wrap(t, 4) / 4;
    float flick = f < 0.92f ? 0.95f
                            : (f < 0.94f ? 0.95f - 30 * (f - 0.92f)
                                         : (f < 0.96f ? 0.35f + 32.5f * (f - 0.94f)
                                                      : 1 - 1.25f * (f - 0.96f)));
    rgb(th.a, flick);
    TextCentered(font_mono_, top_y_, th.label, s4, false);

    const char* mode = anim->cur_status == BATTERY_STATUS_FULL ? "FULL" : kModes[Tier()];
    rgb(th.a, 0.7f);
    TextCentered(font_mono_, top_y_ + mono_h, mode, s3, false);

    // Watts block: the ergdev mark (faint: 15% of the accent, the least that
    // still shows on the OLED), the live wattage, then volts and amps.
    int y = disc_y_ + disc_size_ + static_cast<int>(kGap * scale_);
    if (font_tiny_) {
        rgb(th.a, 0.15f);
        TextCentered(font_tiny_, y, "ergdev", s2 / 2, false);
        y += font_tiny_->char_height - s2 / 2;
    }
    if (font_watts_ && font_unit_) {
        std::string num = StringPrintf("%.1f", watts_);
        std::string unit = " W";
        int w = TextWidth(font_watts_, num, 0) + TextWidth(font_unit_, unit, 0);
        int x = (screen_width_ - w) / 2;
        gr_color(255, 255, 255, 255);
        Text(font_watts_, x, y, num, 0, false);
        rgb(th.a, 1);
        Text(font_unit_, x + TextWidth(font_watts_, num, 0),
             y + font_watts_->char_height - font_unit_->char_height, unit, 0, false);
        y += font_watts_->char_height;
    }
    gr_color(143, 184, 194, 255);
    TextCentered(font_mono_, y, StringPrintf("%.2f V | %.2f A", volts_, amps_), s2, false);
}

void ReactorDraw::draw_battery(const animation* anim) {
    if (!graphics_available || !disc_ || !background_) {
        HealthdDraw::draw_battery(anim);
        return;
    }

    int64_t now = now_ms();
    ReadPowerSupply(now);
    BuildBackground();

    // Advance design time at the current tier's speed, so a tier change speeds
    // the motion up or down without a jump. Gaps (screen off) don't count.
    float dt = last_ms_ ? std::min(now - last_ms_, int64_t{200}) / 1000.0f : 0;
    last_ms_ = now;
    tau_ = fmodf(tau_ + dt / kSpeed[Tier()], 3600);
    float t = (now - start_ms_) / 1000.0f;

    int level = anim->cur_status == BATTERY_STATUS_FULL ? 100 : std::max(anim->cur_level, 0);

    gr_blit(background_.get(), 0, 0, screen_width_, screen_height_, 0, 0);
    RenderDisc(tau_, level);
    DrawParticles(tau_);
    gr_blit(disc_.get(), 0, 0, disc_size_, disc_size_, disc_x_, disc_y_);
    DrawText(anim, t);
}
