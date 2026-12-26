#pragma once

#include <qmap.h>

#include <optional>

namespace caelestia::shell::services::sensorslib {

void ensureInit();

[[nodiscard]] std::optional<double> cpuPackageTemp();
[[nodiscard]] QMap<int, double> cpuPackageTemps();
[[nodiscard]] std::optional<double> gpuPciAverageTemp();

} // namespace caelestia::shell::services::sensorslib
