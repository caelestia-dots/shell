#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qvariant.h>
#include <qvariantlist.h>
#include <qvariantmap.h>

namespace caelestia::shell::services {

class FontCatalogue : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList uiThemes READ uiThemes NOTIFY catalogueChanged)
    Q_PROPERTY(QVariantList monoThemes READ monoThemes NOTIFY catalogueChanged)

public:
    explicit FontCatalogue(QObject* parent = nullptr);

    [[nodiscard]] QVariantList uiThemes() const;
    [[nodiscard]] QVariantList monoThemes() const;

    Q_INVOKABLE [[nodiscard]] QVariantList query(const QString& role, const QString& search) const;
    Q_INVOKABLE [[nodiscard]] QVariantList search(const QString& role, const QString& search, bool fuzzy) const;
    Q_INVOKABLE [[nodiscard]] QVariantMap resolveTheme(const QString& role, const QString& familyOrId) const;
    Q_INVOKABLE static void previewUi(const QString& headline, const QString& title, const QString& body,
        const QString& label, const QString& clock, const QString& workspaces);
    Q_INVOKABLE static void previewMono(const QString& mono);
    Q_INVOKABLE static void clearPreview();
    Q_INVOKABLE void reload();

signals:
    void catalogueChanged();

private:
    QVariantList m_uiThemes;
    QVariantList m_monoThemes;
    QStringList m_installedUiFamilies;
    QStringList m_installedMonoFamilies;
};

} // namespace caelestia::shell::services
