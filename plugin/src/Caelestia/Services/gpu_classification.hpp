#pragma once

#include <algorithm>
#include <array>
#include <cstdint>
#include <string>
#include <string_view>

namespace caelestia::shell::services {

enum class GpuVendor : std::uint8_t {
    Unknown,
    Nvidia,
    Amd,
    Intel,
};

enum class GpuFormFactor : std::uint8_t {
    Unknown,
    Integrated,
    Discrete,
};

inline std::string gpuClassificationLower(std::string_view value) {
    std::string result(value);
    for (char& ch : result) {
        if (ch >= 'A' && ch <= 'Z') {
            ch = static_cast<char>(ch - 'A' + 'a');
        }
    }
    return result;
}

template <std::size_t N>
inline bool gpuClassificationEqualsAny(std::string_view value, const std::array<std::string_view, N>& candidates) {
    return std::ranges::any_of(candidates, [value](const auto candidate) {
        return value == candidate;
    });
}

template <std::size_t N>
inline bool gpuClassificationContainsAny(std::string_view value, const std::array<std::string_view, N>& candidates) {
    return std::ranges::any_of(candidates, [value](const auto candidate) {
        return value.find(candidate) != std::string::npos;
    });
}

inline GpuVendor gpuVendorFromId(std::string_view value) {
    std::string id(value);
    if (id.starts_with("0x") || id.starts_with("0X")) {
        id.erase(0, 2);
    }
    id = gpuClassificationLower(id);
    if (id == "10de") {
        return GpuVendor::Nvidia;
    }
    if (id == "1002") {
        return GpuVendor::Amd;
    }
    if (id == "8086") {
        return GpuVendor::Intel;
    }
    return GpuVendor::Unknown;
}

inline GpuFormFactor classifyAmd(std::string_view id, std::string_view name) {
    static constexpr std::array<std::string_view, 45> k_integratedIds = {
        "1114",
        "1304",
        "1305",
        "1306",
        "1307",
        "1309",
        "130a",
        "130b",
        "130c",
        "130d",
        "130e",
        "130f",
        "1310",
        "1311",
        "1312",
        "1313",
        "1315",
        "1316",
        "1317",
        "1318",
        "131b",
        "131c",
        "131d",
        "13c0",
        "1435",
        "1506",
        "150e",
        "1586",
        "15bf",
        "15c8",
        "15d8",
        "15dd",
        "15e7",
        "1636",
        "1638",
        "163f",
        "164c",
        "164d",
        "164e",
        "164f",
        "1681",
        "1900",
        "1901",
        "1902",
        "98e4",
    };
    if (gpuClassificationEqualsAny(id, k_integratedIds)) {
        return GpuFormFactor::Integrated;
    }

    static constexpr std::array<std::string_view, 15> k_integratedNames = {
        "kaveri",
        "stoney",
        "trinity",
        "renoir",
        "cezanne",
        "barcelo",
        "rembrandt",
        "mendocino",
        "phoenix",
        "hawk point",
        "strix point",
        "radeon vega 8",
        "radeon vega 11",
        "vega 8",
        "vega 11",
    };
    if (gpuClassificationContainsAny(name, k_integratedNames)) {
        return GpuFormFactor::Integrated;
    }

    static constexpr std::array<std::string_view, 6> k_discreteNames = {
        "radeon rx",
        "radeon pro",
        "rx 5700",
        "rx 6600",
        "rx 7600",
        "rx 7900",
    };
    return gpuClassificationContainsAny(name, k_discreteNames) ? GpuFormFactor::Discrete : GpuFormFactor::Unknown;
}

inline GpuFormFactor classifyIntel(std::string_view id, std::string_view name) {
    static constexpr std::array<std::string_view, 27> k_integratedIds = {
        "0042",
        "4f80",
        "4f81",
        "4f82",
        "4f83",
        "4f84",
        "4f85",
        "4f86",
        "4f87",
        "4f88",
        "64a0",
        "7d55",
        "a780",
        "a78b",
        "b080",
        "b081",
        "b082",
        "b083",
        "b084",
        "b085",
        "b086",
        "b087",
        "b08f",
        "b090",
        "b0a0",
        "b0b0",
        "b0ff",
    };
    if (gpuClassificationEqualsAny(id, k_integratedIds)) {
        return GpuFormFactor::Integrated;
    }

    static constexpr std::array<std::string_view, 28> k_discreteIds = {
        "5690",
        "5691",
        "5692",
        "5693",
        "5694",
        "5696",
        "5697",
        "56a0",
        "56a1",
        "56a2",
        "56a5",
        "56a6",
        "56b0",
        "56b1",
        "56b2",
        "56b3",
        "56ba",
        "56bb",
        "56bc",
        "56bd",
        "56be",
        "56bf",
        "e20b",
        "e20c",
        "e211",
        "e212",
        "e222",
        "e223",
    };
    if (gpuClassificationEqualsAny(id, k_discreteIds)) {
        return GpuFormFactor::Discrete;
    }

    if (name.find("panther lake") != std::string::npos || name.find("arc graphics") != std::string::npos) {
        return GpuFormFactor::Integrated;
    }
    if (name.find("arc a") != std::string::npos || name.find("arc b") != std::string::npos ||
        name.find("arc pro") != std::string::npos) {
        return GpuFormFactor::Discrete;
    }
    if (name.find("uhd") != std::string::npos || name.find("iris") != std::string::npos ||
        name.find("hd graphics") != std::string::npos || name.find("xe graphics") != std::string::npos) {
        return GpuFormFactor::Integrated;
    }
    return GpuFormFactor::Unknown;
}

inline GpuFormFactor classifyGpu(GpuVendor vendor, std::string_view deviceId, std::string_view rawName) {
    if (vendor == GpuVendor::Nvidia) {
        return GpuFormFactor::Discrete;
    }

    const std::string id = gpuClassificationLower(deviceId);
    const std::string name = gpuClassificationLower(rawName);
    if (vendor == GpuVendor::Amd) {
        return classifyAmd(id, name);
    }
    if (vendor == GpuVendor::Intel) {
        return classifyIntel(id, name);
    }
    return GpuFormFactor::Unknown;
}

inline bool intelUsesIhd(std::string_view deviceId, std::string_view rawName) {
    const std::string id = gpuClassificationLower(deviceId);
    const std::string name = gpuClassificationLower(rawName);
    if (name.find("iris xe") != std::string::npos) {
        return false;
    }

    static constexpr std::array<std::string_view, 7> k_modernNames = {
        "arc",
        "tiger lake",
        "alder lake",
        "raptor lake",
        "meteor lake",
        "lunar lake",
        "panther lake",
    };
    if (gpuClassificationContainsAny(name, k_modernNames)) {
        return true;
    }

    static constexpr std::array<std::string_view, 10> k_modernIds = {
        "56a0",
        "56a1",
        "56a2",
        "56a5",
        "56a6",
        "64a0",
        "7d55",
        "a780",
        "a78b",
        "e20b",
    };
    return gpuClassificationEqualsAny(id, k_modernIds);
}

} // namespace caelestia::shell::services
