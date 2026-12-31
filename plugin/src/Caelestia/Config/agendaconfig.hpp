#pragma once

#include <qstring.h>
#include <qstringlist.h>

#include "settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;

class AgendaCalendarSource : public settings::ObjectNode {
    CONFIG_NODE(AgendaCalendarSource, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(QString, id, {})
    CONFIG_PROPERTY(QString, name, {})
    CONFIG_PROPERTY(QString, type, u"ics"_s)
    CONFIG_PROPERTY(QString, url, {})
    CONFIG_PROPERTY(QString, username, {})
    CONFIG_PROPERTY(QString, color, {})
    CONFIG_PROPERTY(QString, secretKey, {})
};
CONFIG_LIST_TYPE(AgendaCalendarSource, AgendaCalendarSourceList)

class AgendaTaskSource : public settings::ObjectNode {
    CONFIG_NODE(AgendaTaskSource, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(QString, id, {})
    CONFIG_PROPERTY(QString, name, {})
    CONFIG_PROPERTY(QString, type, u"local"_s)
    CONFIG_PROPERTY(QString, url, {})
    CONFIG_PROPERTY(QString, username, {})
    CONFIG_PROPERTY(QStringList, readOnlyProjects, {})
    CONFIG_PROPERTY(QString, secretKey, {})
};
CONFIG_LIST_TYPE(AgendaTaskSource, AgendaTaskSourceList)

class AgendaConfig : public settings::ObjectNode {
    CONFIG_NODE(AgendaConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, showCalendar, true)
    CONFIG_PROPERTY(bool, showTasks, true)
    CONFIG_GLOBAL_PROPERTY(int, calendarDays, 7)
    CONFIG_GLOBAL_PROPERTY(int, taskDays, 3)
    CONFIG_GLOBAL_PROPERTY(int, refreshInterval, 300)
    CONFIG_GLOBAL_LIST(AgendaCalendarSourceList, calendarSources, {})
    CONFIG_GLOBAL_LIST(AgendaTaskSourceList, taskSources, {})
};

} // namespace caelestia::shell::config
