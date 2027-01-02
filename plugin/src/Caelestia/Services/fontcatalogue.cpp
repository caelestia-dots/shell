#include "fontcatalogue.hpp"

#include <qfile.h>
#include <qfontdatabase.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qjsonparseerror.h>
#include <qjsonvalue.h>
#include <qloggingcategory.h>
#include <qset.h>
#include <qstandardpaths.h>
#include <qstring.h>
#include <qstringlist.h>

#include <algorithm>
#include <optional>
#include <utility>

#include "config/font.hpp"
#include "config/rootnodes.hpp"
#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcFontCatalogue, "caelestia.services.fontcatalogue", QtInfoMsg)

using Qt::StringLiterals::operator""_s;
using util::i18n::mark;
using util::i18n::unmark;

struct UiThemeSpec {
    QString id;
    QString name;
    QString description;
    QString family;
    QString kind;
    QString note;
    qreal cardScale = 1.0;
};

struct MonoThemeSpec {
    QString id;
    QString name;
    QString description;
    QString family;
    qreal cardScale = 1.0;
};

const QList<UiThemeSpec>& uiThemeSpecs() {
    static const QList<UiThemeSpec> k_specs = {
        {
            .id = u"caelestia"_s,
            .name = u"Caelestia"_s,
            .description = mark(u"Caelestia shell default look"_s),
            .family = u"GoogleSansFlex"_s,
            .kind = u"full-ui"_s,
            .note = u"Proportional UI face designed for the Caelestia shell"_s,
        },
        {
            .id = u"clean"_s,
            .name = u"Clean"_s,
            .description = mark(u"Clean, friendly and familiar"_s),
            .family = u"Rubik"_s,
            .kind = u"full-ui"_s,
            .note = u"Proportional UI face for body and headings"_s,
        },
        {
            .id = u"serif"_s,
            .name = u"Serif"_s,
            .description = mark(u"Elegant editorial serif"_s),
            .family = u"Playfair Display"_s,
            .kind = u"full-ui"_s,
            .note = u"Readable editorial serif for body and headings"_s,
        },
        {
            .id = u"rounded"_s,
            .name = u"Rounded"_s,
            .description = mark(u"Friendly soft rounded"_s),
            .family = u"Fredoka"_s,
            .kind = u"full-ui"_s,
            .note = u"Readable rounded UI face for body and headings"_s,
        },
        {
            .id = u"pixel"_s,
            .name = u"Pixel"_s,
            .description = mark(u"Chunky 8-bit retro look"_s),
            .family = u"Pixelify Sans"_s,
            .kind = u"display"_s,
            .note = u"Pixel display face applied to all UI roles"_s,
        },
        {
            .id = u"roman"_s,
            .name = u"Roman"_s,
            .description = mark(u"Ornate imperial capitals everywhere"_s),
            .family = u"Cinzel Decorative"_s,
            .kind = u"display"_s,
            .note = u"Wide ornamental capitals applied to all UI roles"_s,
        },
        {
            .id = u"handwritten"_s,
            .name = u"Handwritten"_s,
            .description = mark(u"Casual handwritten look everywhere"_s),
            .family = u"Caveat"_s,
            .kind = u"display"_s,
            .note = u"Handwritten face applied to all UI roles"_s,
        },
        {
            .id = u"futuristic"_s,
            .name = u"Futuristic"_s,
            .description = mark(u"Sleek sci-fi lettering everywhere"_s),
            .family = u"Orbitron"_s,
            .kind = u"display"_s,
            .note = u"Wide sci-fi face applied to all UI roles"_s,
        },
        {
            .id = u"gothic"_s,
            .name = u"Gothic"_s,
            .description = mark(u"Dark medieval blackletter look"_s),
            .family = u"UnifrakturMaguntia"_s,
            .kind = u"display"_s,
            .note = u"Blackletter face applied to all UI roles"_s,
        },
        {
            .id = u"artdeco"_s,
            .name = u"Art Deco"_s,
            .description = mark(u"Jazz-age geometric look everywhere"_s),
            .family = u"Poiret One"_s,
            .kind = u"display"_s,
            .note = u"Thin geometric display face applied to all UI roles"_s,
        },
        {
            .id = u"comic"_s,
            .name = u"Comic"_s,
            .description = mark(u"Bold comic-book caps everywhere"_s),
            .family = u"Bangers"_s,
            .kind = u"display"_s,
            .note = u"All-caps comic face applied to all UI roles"_s,
        },
        {
            .id = u"typewriter"_s,
            .name = u"Typewriter"_s,
            .description = mark(u"Classic typed-page feel"_s),
            .family = u"Courier Prime"_s,
            .kind = u"mono-ui"_s,
            .note = u"Monospaced UI; wider cells, sizes tuned"_s,
        },
        {
            .id = u"retro"_s,
            .name = u"Retro"_s,
            .description = mark(u"Quirky space-age character"_s),
            .family = u"Space Mono"_s,
            .kind = u"mono-ui"_s,
            .note = u"Tall monospaced UI; wider/taller metrics, sizes tuned"_s,
            .cardScale = 0.92,
        },
        {
            .id = u"minecraft"_s,
            .name = u"Minecraft"_s,
            .description = mark(u"Blocky Minecraft-style look"_s),
            .family = u"Monocraft"_s,
            .kind = u"mono-ui"_s,
            .note = u"Blocky monospaced UI; wide cells, sizes tuned"_s,
            .cardScale = 0.9,
        },
        {
            .id = u"humanist"_s,
            .name = u"Humanist"_s,
            .description = mark(u"Warm humanist lettering"_s),
            .family = u"Inconsolata"_s,
            .kind = u"mono-ui"_s,
            .note = u"Narrow monospaced UI; low x-height, sizes tuned"_s,
            .cardScale = 1.05,
        },
        {
            .id = u"technical"_s,
            .name = u"Technical"_s,
            .description = mark(u"Aerospace dashboard look"_s),
            .family = u"B612 Mono"_s,
            .kind = u"mono-ui"_s,
            .note = u"Wide monospaced UI; headings tightened, sizes tuned"_s,
            .cardScale = 0.92,
        },
        {
            .id = u"code"_s,
            .name = u"Code"_s,
            .description = mark(u"Ligature-rich coding look"_s),
            .family = u"Fira Code"_s,
            .kind = u"mono-ui"_s,
            .note = u"Tall monospaced UI; wider cells, sizes tuned"_s,
        },
        {
            .id = u"cascadia"_s,
            .name = u"Cascadia"_s,
            .description = mark(u"Crisp Cascadia coding mono look"_s),
            .family = u"CaskaydiaCove NF"_s,
            .kind = u"mono-ui"_s,
            .note = u"Balanced monospaced UI"_s,
        },
        {
            .id = u"terminal"_s,
            .name = u"Terminal"_s,
            .description = mark(u"Crisp JetBrains coding mono look"_s),
            .family = u"JetBrainsMono Nerd Font"_s,
            .kind = u"mono-ui"_s,
            .note = u"Tall monospaced UI; wider cells, sizes tuned"_s,
        },
        {
            .id = u"crt"_s,
            .name = u"CRT"_s,
            .description = mark(u"Chunky CRT terminal pixels"_s),
            .family = u"VT323"_s,
            .kind = u"mono-ui"_s,
            .note = u"Low-x-height pixel mono; enlarged for legibility"_s,
            .cardScale = 1.1,
        },
        {
            .id = u"manuscript"_s,
            .name = u"Manuscript"_s,
            .description = mark(u"Old manuscript typewriter serif"_s),
            .family = u"Cutive Mono"_s,
            .kind = u"mono-ui"_s,
            .note = u"Small-x-height typewriter mono; enlarged for legibility"_s,
        },
        {
            .id = u"hud"_s,
            .name = u"HUD"_s,
            .description = mark(u"Slim sci-fi terminal HUD"_s),
            .family = u"Share Tech Mono"_s,
            .kind = u"mono-ui"_s,
            .note = u"Narrow monospaced UI; slightly enlarged"_s,
        },
    };
    return k_specs;
}

const QList<MonoThemeSpec>& monoThemeSpecs() {
    static const QList<MonoThemeSpec> k_specs = {
        {
            .id = u"caelestia"_s,
            .name = u"Caelestia"_s,
            .description = mark(u"Caelestia's default coding look"_s),
            .family = u"CaskaydiaCove NF"_s,
        },
        {
            .id = u"clean"_s,
            .name = u"Clean"_s,
            .description = mark(u"Crisp neutral coding mono"_s),
            .family = u"JetBrainsMono Nerd Font"_s,
        },
        {
            .id = u"pixel"_s,
            .name = u"Pixel"_s,
            .description = mark(u"Blocky terminal retro"_s),
            .family = u"VT323"_s,
            .cardScale = 1.1,
        },
        {
            .id = u"roman"_s,
            .name = u"Roman"_s,
            .description = mark(u"Old-world typewriter serif"_s),
            .family = u"Cutive Mono"_s,
            .cardScale = 1.0,
        },
        {
            .id = u"typewriter"_s,
            .name = u"Typewriter"_s,
            .description = mark(u"Classic typed-page mono"_s),
            .family = u"Courier Prime"_s,
            .cardScale = 1.05,
        },
        {
            .id = u"retro"_s,
            .name = u"Retro"_s,
            .description = mark(u"Quirky space-age mono"_s),
            .family = u"Space Mono"_s,
            .cardScale = 0.95,
        },
        {
            .id = u"futuristic"_s,
            .name = u"Futuristic"_s,
            .description = mark(u"Slim sci-fi terminal"_s),
            .family = u"Share Tech Mono"_s,
        },
        {
            .id = u"minecraft"_s,
            .name = u"Minecraft"_s,
            .description = mark(u"Blocky Minecraft-style mono"_s),
            .family = u"Monocraft"_s,
            .cardScale = 0.95,
        },
        {
            .id = u"humanist"_s,
            .name = u"Humanist"_s,
            .description = mark(u"Warm humanist terminal"_s),
            .family = u"Inconsolata"_s,
            .cardScale = 1.0,
        },
        {
            .id = u"technical"_s,
            .name = u"Technical"_s,
            .description = mark(u"Aerospace dashboard mono"_s),
            .family = u"B612 Mono"_s,
        },
        {
            .id = u"code"_s,
            .name = u"Code"_s,
            .description = mark(u"Ligature-rich coding mono"_s),
            .family = u"Fira Code"_s,
        },
    };
    return k_specs;
}

QString labelForKind(const QString& kind) {
    if (kind == u"full-ui"_s)
        return u"FULL UI"_s;
    if (kind == u"display"_s)
        return u"DISPLAY"_s;
    if (kind == u"mono-ui"_s)
        return u"MONO UI"_s;
    return u"CUSTOM"_s;
}

QVariantMap defaultUiTuning() {
    return {
        { u"cardScale"_s, 1.0 },
    };
}

QVariantMap defaultMonoTuning() {
    return {
        { u"cardScale"_s, 1.0 },
    };
}

QVariantMap buildUiTheme(const UiThemeSpec& spec) {
    QVariantMap tuning = defaultUiTuning();
    tuning.insert(u"cardScale"_s, spec.cardScale);

    QVariantMap roles{
        { u"headline"_s, spec.family },
        { u"title"_s, spec.family },
        { u"body"_s, spec.family },
        { u"label"_s, spec.family },
    };
    QVariantMap tuningPair{
        { u"ui"_s, tuning },
        { u"mono"_s, QVariant() },
    };
    QVariantMap suitability{
        { u"kind"_s, spec.kind },
        { u"label"_s, labelForKind(spec.kind) },
        { u"note"_s, spec.note },
    };
    QVariantMap suitabilityPair{
        { u"ui"_s, suitability },
        { u"mono"_s, QVariant() },
    };

    return {
        { u"id"_s, spec.id },
        { u"name"_s, spec.name },
        { u"description"_s, spec.description },
        { u"family"_s, spec.family },
        { u"mono"_s, false },
        { u"roles"_s, roles },
        { u"tuning"_s, tuningPair },
        { u"suitability"_s, suitabilityPair },
    };
}

QVariantMap buildMonoTheme(const MonoThemeSpec& spec) {
    QVariantMap tuning = defaultMonoTuning();
    tuning.insert(u"cardScale"_s, spec.cardScale);

    QVariantMap roles{
        { u"mono"_s, spec.family },
    };
    QVariantMap tuningPair{
        { u"ui"_s, QVariant() },
        { u"mono"_s, tuning },
    };
    QVariantMap suitability{
        { u"kind"_s, u"mono"_s },
        { u"label"_s, u"MONO"_s },
        { u"note"_s, u"Terminal / code monospace"_s },
    };
    QVariantMap suitabilityPair{
        { u"ui"_s, QVariant() },
        { u"mono"_s, suitability },
    };

    return {
        { u"id"_s, spec.id },
        { u"name"_s, spec.name },
        { u"description"_s, spec.description },
        { u"family"_s, spec.family },
        { u"mono"_s, true },
        { u"roles"_s, roles },
        { u"tuning"_s, tuningPair },
        { u"suitability"_s, suitabilityPair },
    };
}

QVariantMap customSuitability(const QString& kind, const QString& label, const QString& note) {
    return {
        { u"kind"_s, kind },
        { u"label"_s, label },
        { u"note"_s, note },
    };
}

QVariantMap makeCustomTheme(const QString& role, const QString& family) {
    const QVariantMap suitability = customSuitability(u"custom"_s, u"CUSTOM"_s, u"Not in the curated list"_s);
    const QString description = mark(u"Custom family outside the curated list"_s);
    if (role == u"mono"_s) {
        QVariantMap roles{
            { u"mono"_s, family },
        };
        QVariantMap tuningPair{
            { u"ui"_s, QVariant() },
            { u"mono"_s, defaultMonoTuning() },
        };
        QVariantMap suitabilityPair{
            { u"ui"_s, QVariant() },
            { u"mono"_s, suitability },
        };
        return {
            { u"id"_s, family },
            { u"name"_s, family },
            { u"description"_s, description },
            { u"family"_s, family },
            { u"mono"_s, true },
            { u"roles"_s, roles },
            { u"tuning"_s, tuningPair },
            { u"suitability"_s, suitabilityPair },
        };
    }

    QVariantMap roles{
        { u"headline"_s, family },
        { u"title"_s, family },
        { u"body"_s, family },
        { u"label"_s, family },
    };
    QVariantMap tuningPair{
        { u"ui"_s, defaultUiTuning() },
        { u"mono"_s, QVariant() },
    };
    QVariantMap suitabilityPair{
        { u"ui"_s, suitability },
        { u"mono"_s, QVariant() },
    };
    return {
        { u"id"_s, family },
        { u"name"_s, family },
        { u"description"_s, description },
        { u"family"_s, family },
        { u"mono"_s, false },
        { u"roles"_s, roles },
        { u"tuning"_s, tuningPair },
        { u"suitability"_s, suitabilityPair },
    };
}

QVariantMap parseUiTuningFromJson(const QJsonValue& value) {
    QVariantMap tuning = defaultUiTuning();
    const QJsonObject obj = value.toObject();
    if (obj.isEmpty())
        return tuning;

    if (obj.contains(u"cardScale"_s))
        tuning.insert(u"cardScale"_s, obj.value(u"cardScale"_s).toDouble(1.0));
    return tuning;
}

QVariantMap parseMonoTuningFromJson(const QJsonValue& value) {
    QVariantMap tuning = defaultMonoTuning();
    const QJsonObject obj = value.toObject();
    if (obj.isEmpty())
        return tuning;

    if (obj.contains(u"cardScale"_s))
        tuning.insert(u"cardScale"_s, obj.value(u"cardScale"_s).toDouble(1.0));
    return tuning;
}

QVariantMap parseSuitability(const QJsonValue& value, const QString& kind, const QString& label, const QString& note) {
    const QJsonObject obj = value.toObject();
    if (obj.isEmpty())
        return customSuitability(kind, label, note);

    const QString parsedKind = obj.value(u"kind"_s).toString();
    const QString parsedLabel = obj.value(u"label"_s).toString();
    const QString parsedNote = obj.value(u"note"_s).toString();
    return customSuitability(parsedKind.isEmpty() ? kind : parsedKind, parsedLabel.isEmpty() ? label : parsedLabel,
        parsedNote.isEmpty() ? note : parsedNote);
}

QVariantMap parseRoles(const QJsonObject& obj, const QString& role, const QString& family) {
    const QJsonObject rolesObj = obj.value(u"roles"_s).toObject();
    if (role == u"mono"_s) {
        const QString mono = rolesObj.value(u"mono"_s).toString().trimmed();
        return { { u"mono"_s, mono.isEmpty() ? family : mono } };
    }

    QVariantMap roles;
    for (const QString& key : { u"headline"_s, u"title"_s, u"body"_s, u"label"_s }) {
        const QString value = rolesObj.value(key).toString().trimmed();
        roles.insert(key, value.isEmpty() ? family : value);
    }
    return roles;
}

std::optional<QVariantMap> parseCustomTheme(const QJsonObject& obj) {
    const QString family = obj.value(u"family"_s).toString().trimmed();
    if (family.isEmpty())
        return std::nullopt;

    QString id = obj.value(u"id"_s).toString().trimmed();
    if (id.isEmpty())
        id = family;
    QString name = obj.value(u"name"_s).toString();
    if (name.isEmpty())
        name = id;
    QString description = obj.value(u"description"_s).toString();
    if (description.isEmpty())
        description = mark(u"User-defined theme"_s);

    const bool mono = obj.value(u"mono"_s).toBool(false);
    const QJsonObject tuningObj = obj.value(u"tuning"_s).toObject();
    const QJsonObject suitabilityObj = obj.value(u"suitability"_s).toObject();
    const QString role = mono ? u"mono"_s : u"ui"_s;
    const QVariantMap roles = parseRoles(obj, role, family);

    if (mono) {
        QVariantMap tuningPair{
            { u"ui"_s, QVariant() },
            { u"mono"_s, parseMonoTuningFromJson(tuningObj.value(u"mono"_s)) },
        };
        QVariantMap suitabilityPair{
            { u"ui"_s, QVariant() },
            {
                u"mono"_s,
                parseSuitability(suitabilityObj.value(u"mono"_s), u"custom"_s, u"CUSTOM"_s, u"User-defined theme"_s),
            },
        };
        return QVariantMap{
            { u"id"_s, id },
            { u"name"_s, name },
            { u"description"_s, description },
            { u"family"_s, family },
            { u"mono"_s, true },
            { u"roles"_s, roles },
            { u"tuning"_s, tuningPair },
            { u"suitability"_s, suitabilityPair },
        };
    }

    QVariantMap tuningPair{
        { u"ui"_s, parseUiTuningFromJson(tuningObj.value(u"ui"_s)) },
        { u"mono"_s, QVariant() },
    };
    QVariantMap suitabilityPair{
        { u"ui"_s, parseSuitability(suitabilityObj.value(u"ui"_s), u"custom"_s, u"CUSTOM"_s, u"User-defined theme"_s) },
        { u"mono"_s, QVariant() },
    };
    return QVariantMap{
        { u"id"_s, id },
        { u"name"_s, name },
        { u"description"_s, description },
        { u"family"_s, family },
        { u"mono"_s, false },
        { u"roles"_s, roles },
        { u"tuning"_s, tuningPair },
        { u"suitability"_s, suitabilityPair },
    };
}

bool matchesText(const QString& haystack, const QString& needle, bool fuzzy) {
    if (!fuzzy)
        return haystack.contains(needle, Qt::CaseInsensitive);

    const QString foldedHaystack = haystack.toCaseFolded();
    const QString foldedNeedle = needle.toCaseFolded();
    qsizetype pos = 0;
    for (const QChar c : foldedNeedle) {
        pos = foldedHaystack.indexOf(c, pos);
        if (pos < 0)
            return false;
        ++pos;
    }
    return true;
}

bool matchesTheme(const QVariantMap& theme, const QString& role, const QString& query, bool fuzzy) {
    QStringList parts{
        theme.value(u"id"_s).toString(),
        theme.value(u"name"_s).toString(),
        unmark(theme.value(u"description"_s).toString()),
        theme.value(u"family"_s).toString(),
    };
    const QVariantMap suitability = theme.value(u"suitability"_s).toMap().value(role).toMap();
    parts << suitability.value(u"label"_s).toString() << suitability.value(u"note"_s).toString();
    const QVariantMap roles = theme.value(u"roles"_s).toMap();
    for (const QVariant& value : roles)
        parts << value.toString();
    return matchesText(parts.join(u" "_s), query, fuzzy);
}

QVariantMap findTheme(const QVariantList& themes, const QString& lookup) {
    const QString folded = lookup.toCaseFolded();
    for (const QVariant& value : themes) {
        const QVariantMap theme = value.toMap();
        if (theme.value(u"id"_s).toString().toCaseFolded() == folded)
            return theme;
    }
    for (const QVariant& value : themes) {
        const QVariantMap theme = value.toMap();
        if (theme.value(u"family"_s).toString().toCaseFolded() == folded)
            return theme;
    }
    return {};
}

bool isExcludedFamily(const QString& family) {
    static const QStringList k_excluded = {
        u"material symbols"_s,
        u"material icons"_s,
        u"noto color emoji"_s,
        u"noto emoji"_s,
        u"twemoji"_s,
        u"emojione"_s,
        u"joypixels"_s,
        u"font awesome"_s,
        u"fontawesome"_s,
        u"symbols nerd font"_s,
        u"weather icons"_s,
        u"codicon"_s,
        u"segoe fluent icons"_s,
        u"segoe mdl2"_s,
    };
    const QString folded = family.toCaseFolded();
    return std::ranges::any_of(k_excluded, [&folded](const QString& excluded) {
        return folded.contains(excluded);
    });
}

bool keepFamily(const QString& family, const QSet<QString>& installed) {
    if (family.isEmpty() || isExcludedFamily(family))
        return false;
    static const QSet<QString> k_defaults = {
        u"GoogleSansFlex"_s,
        u"CaskaydiaCove NF"_s,
        u"Rubik"_s,
    };
    if (k_defaults.contains(family))
        return true;
    return installed.contains(family.toCaseFolded());
}

QVariantList buildCuratedUiThemes(const QSet<QString>& installed) {
    QVariantList themes;
    for (const UiThemeSpec& spec : uiThemeSpecs()) {
        if (keepFamily(spec.family, installed))
            themes.append(QVariant::fromValue(buildUiTheme(spec)));
    }
    return themes;
}

QVariantList buildCuratedMonoThemes(const QSet<QString>& installed) {
    QVariantList themes;
    for (const MonoThemeSpec& spec : monoThemeSpecs()) {
        if (keepFamily(spec.family, installed))
            themes.append(QVariant::fromValue(buildMonoTheme(spec)));
    }
    return themes;
}

QVariantList loadCustomThemes() {
    const QString path =
        QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + u"/caelestia/fonts.json"_s;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};

    QJsonParseError error;
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll(), &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) {
        qCWarning(lcFontCatalogue) << "Failed to parse" << path << error.errorString();
        return {};
    }

    const QJsonValue custom = doc.object().value(u"customThemes"_s);
    if (!custom.isArray())
        return {};

    const QJsonArray customThemes = custom.toArray();
    QVariantList themes;
    for (const auto& value : customThemes) {
        if (!value.isObject())
            continue;
        if (const auto theme = parseCustomTheme(value.toObject()))
            themes.append(QVariant::fromValue(*theme));
    }
    return themes;
}

void mergeCustomTheme(QVariantList& themes, const QVariantMap& theme) {
    const QString id = theme.value(u"id"_s).toString();
    const auto it = std::ranges::find_if(themes, [&id](const QVariant& value) {
        return value.toMap().value(u"id"_s).toString() == id;
    });
    if (it != themes.end())
        *it = theme;
    else
        themes.append(theme);
}

void mergeCustomThemes(QVariantList& uiThemes, QVariantList& monoThemes, const QSet<QString>& installed) {
    const QVariantList customThemes = loadCustomThemes();
    for (const auto& custom : customThemes) {
        const QVariantMap theme = custom.toMap();
        if (!keepFamily(theme.value(u"family"_s).toString(), installed))
            continue;

        if (theme.value(u"mono"_s).toBool())
            mergeCustomTheme(monoThemes, theme);
        else
            mergeCustomTheme(uiThemes, theme);
    }
}

} // namespace

namespace caelestia::shell::services {

FontCatalogue::FontCatalogue(QObject* parent)
    : QObject(parent) {
    reload();
}

QVariantList FontCatalogue::uiThemes() const {
    return m_uiThemes;
}

QVariantList FontCatalogue::monoThemes() const {
    return m_monoThemes;
}

QVariantList FontCatalogue::query(const QString& role, const QString& search) const {
    return this->search(role, search, config::ConfigSingleton::instance()->launcher()->useFuzzy()->fonts());
}

QVariantList FontCatalogue::search(const QString& role, const QString& search, bool fuzzy) const {
    const bool mono = role == u"mono"_s;
    const QVariantList& themes = mono ? m_monoThemes : m_uiThemes;
    const QString query = search.trimmed();
    if (query.isEmpty())
        return themes;

    QVariantList results;
    QSet<QString> knownFamilies;
    for (const QVariant& value : themes) {
        const QVariantMap theme = value.toMap();
        knownFamilies.insert(theme.value(u"family"_s).toString().toCaseFolded());
        if (matchesTheme(theme, role, query, fuzzy))
            results.append(value);
    }

    const QStringList& families = mono ? m_installedMonoFamilies : m_installedUiFamilies;
    for (const QString& family : families) {
        if (knownFamilies.contains(family.toCaseFolded()))
            continue;
        if (!matchesText(family, query, fuzzy))
            continue;
        results.append(QVariant::fromValue(makeCustomTheme(role, family)));
    }
    return results;
}

QVariantMap FontCatalogue::resolveTheme(const QString& role, const QString& familyOrId) const {
    const bool mono = role == u"mono"_s;
    const QVariantList& themes = mono ? m_monoThemes : m_uiThemes;
    const QString lookup = familyOrId.trimmed();
    if (lookup.isEmpty()) {
        QVariantMap defaultTheme = findTheme(themes, u"caelestia"_s);
        if (!defaultTheme.isEmpty())
            return defaultTheme;
        if (!themes.isEmpty())
            return themes.first().toMap();
        return makeCustomTheme(role, mono ? u"CaskaydiaCove NF"_s : u"GoogleSansFlex"_s);
    }

    QVariantMap theme = findTheme(themes, lookup);
    if (!theme.isEmpty())
        return theme;
    return makeCustomTheme(role, lookup);
}

void FontCatalogue::previewUi(const QString& headline, const QString& title, const QString& body, const QString& label,
    const QString& clock, const QString& workspaces) {
    config::FontPreview::instance()->setUiPreview(headline, title, body, label, clock, workspaces);
}

void FontCatalogue::previewMono(const QString& mono) {
    config::FontPreview::instance()->setMonoPreview(mono);
}

void FontCatalogue::clearPreview() {
    config::FontPreview::instance()->clearPreview();
}

void FontCatalogue::reload() {
    QStringList families = QFontDatabase::families();
    std::ranges::sort(families, [](const QString& a, const QString& b) {
        return a.compare(b, Qt::CaseInsensitive) < 0;
    });

    QSet<QString> installed;
    installed.reserve(families.size());
    for (const QString& family : std::as_const(families))
        installed.insert(family.toCaseFolded());

    m_installedUiFamilies.clear();
    m_installedMonoFamilies.clear();
    for (const QString& family : std::as_const(families)) {
        if (family.trimmed().isEmpty() || isExcludedFamily(family))
            continue;
        m_installedUiFamilies.append(family);
        if (QFontDatabase::isFixedPitch(family))
            m_installedMonoFamilies.append(family);
    }

    QVariantList uiThemes = buildCuratedUiThemes(installed);
    QVariantList monoThemes = buildCuratedMonoThemes(installed);
    mergeCustomThemes(uiThemes, monoThemes, installed);

    m_uiThemes = std::move(uiThemes);
    m_monoThemes = std::move(monoThemes);
    emit catalogueChanged();
}

} // namespace caelestia::shell::services
