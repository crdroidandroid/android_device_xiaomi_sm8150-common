// SPDX-License-Identifier: Apache-2.0

// Recognise the camera's perf locks by content (see gen_camera_locks.py).
#pragma once

#include <stdint.h>

#include <algorithm>
#include <iterator>

namespace camperf {

enum class Kind { BOOST, MODE };

struct LockInfo {
    uint64_t hash;
    Kind kind;
    int hint;  // aidl Boost or Mode value
};

inline uint64_t hashList(const int* list, int n) {  // FNV-1a 64 over the LE bytes
    uint64_t h = 0xcbf29ce484222325ull;
    for (int i = 0; i < n; i++) {
        uint32_t v = static_cast<uint32_t>(list[i]);
        for (int b = 0; b < 4; b++) h = (h ^ ((v >> (8 * b)) & 0xff)) * 0x100000001b3ull;
    }
    return h;
}

// kinds/hints are the aidl enums; the table is sorted by hash (gen_camera_locks.py).
template <typename Table>
const LockInfo* match(const Table& table, const int* list, int n) {
    if (!list || n <= 0) return nullptr;
    uint64_t h = hashList(list, n);
    auto it = std::lower_bound(std::begin(table), std::end(table), h,
                               [](const LockInfo& e, uint64_t v) { return e.hash < v; });
    return it != std::end(table) && it->hash == h ? &*it : nullptr;
}

}  // namespace camperf
