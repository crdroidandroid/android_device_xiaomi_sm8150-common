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

#ifndef HEALTHD_DRAW_REACTOR_H
#define HEALTHD_DRAW_REACTOR_H

#include <stdint.h>

#include <memory>
#include <string>
#include <vector>

#include "healthd_draw.h"

// "Reactor" charger screen, selected with "style: reactor" in animation.txt
// (see parsed_animation_style()).
//
// The reactor (rotating dashed rings, the battery level arc, a sweep, a pulsing
// core and inflowing particles) is rendered in software into a surface on every
// frame, since minui has no arc or circle primitives. It reacts to the live
// input power read from the usb power_supply: the charger type picks the
// colours, the wattage picks the speed tier. The frame cadence and the screen
// timeout come from the frame: and animation: lines as usual.
class ReactorDraw : public HealthdDraw {
  public:
    explicit ReactorDraw(animation* anim);

  protected:
    void draw_battery(const animation* anim) override;

  private:
    struct Rgb {
        float r, g, b;
    };

    struct Theme {
        const char* label;
        Rgb a;     // accent
        Rgb b;     // second accent
        Rgb tint;  // background glow
    };

    enum Type { PD, QC3, QC2, STANDARD, USB, NUM_TYPES };

    int Tier() const;
    void ReadPowerSupply(int64_t now_ms);
    void BuildBackground();
    void BuildBase(int level);
    void BuildLevelMasks(int level);
    void RenderDisc(float tau, int level);
    void DrawParticles(float tau);
    void DrawText(const animation* anim, float t);

    uint32_t Pack(const Rgb& c) const;
    Rgb Unpack(uint32_t px) const;
    int TextWidth(const GRFont* font, const std::string& s, int spacing) const;
    void Text(const GRFont* font, int x, int y, const std::string& s, int spacing, bool bold);
    void TextCentered(const GRFont* font, int y, const std::string& s, int spacing, bool bold);

    static const Theme kThemes[NUM_TYPES];

    PixelFormat format_;
    float scale_;  // screen px per design px (the design is 390 px wide)
    int disc_size_;
    int disc_x_, disc_y_;
    int top_y_;

    std::unique_ptr<GRSurface> background_;
    std::unique_ptr<GRSurface> disc_;
    std::vector<float> radius_;  // per disc pixel, in design px
    std::vector<float> angle_;   // per disc pixel, radians clockwise from +x

    // The disc's static layers (background, level track and arc), rebuilt when the
    // level or the charger type changes.
    std::vector<uint32_t> base_;
    int base_level_ = -1;
    int base_type_ = -1;

    // The level number and its glow, as alpha masks over the disc (box mask_*).
    std::vector<uint8_t> digits_mask_;
    std::vector<uint8_t> unit_mask_;
    std::vector<uint8_t> glow_mask_;
    int mask_x_ = 0, mask_y_ = 0, mask_w_ = 0, mask_h_ = 0;
    int mask_level_ = -1;

    GRFont* font_level_ = nullptr;
    GRFont* font_watts_ = nullptr;
    GRFont* font_unit_ = nullptr;
    GRFont* font_mono_ = nullptr;
    GRFont* font_tiny_ = nullptr;

    int type_ = STANDARD;
    int background_type_ = -1;
    float watts_ = 0;
    float volts_ = 0;
    float amps_ = 0;
    int64_t next_read_ms_ = 0;
    int64_t start_ms_ = 0;
    int64_t last_ms_ = 0;
    float tau_ = 0;  // design time, advanced at the tier's speed
};

#endif  // HEALTHD_DRAW_REACTOR_H
