#pragma once

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

class MissionControlConfig : public settings::ObjectNode {
    CONFIG_NODE(MissionControlConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(bool, typeToSearch, true)
    CONFIG_PROPERTY(bool, onDrag, true)
    CONFIG_PROPERTY(bool, followWindow, false)
    CONFIG_PROPERTY(bool, showHints, true)
    CONFIG_PROPERTY(bool, dynamicWorkspaces, true)
    CONFIG_PROPERTY(bool, sequentialNumbering, true)
};

} // namespace caelestia::shell::config
