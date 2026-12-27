import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    // Temperature units (there must be one for each value of the TemperatureUnit enum)
    readonly property list<MenuItem> tempItems: [
        MenuItem {
            text: Tr.tr("Auto")
            value: TemperatureUnit.Auto
        },
        MenuItem {
            text: Tr.tr("°C")
            value: TemperatureUnit.Celsius
        },
        MenuItem {
            text: Tr.tr("°F")
            value: TemperatureUnit.Fahrenheit
        },
        MenuItem {
            text: Tr.tr("K")
            value: TemperatureUnit.Kelvin
        }
    ]

    // Data size units (there must be one for each value of the DataUnit enum)
    readonly property list<MenuItem> dataItems: [
        MenuItem {
            text: Tr.tr("Binary (KiB, MiB)")
            value: DataUnit.Binary
        },
        MenuItem {
            text: Tr.tr("Decimal (KB, MB)")
            value: DataUnit.Decimal
        }
    ]

    // Clock formats (there must be one for each value of the ClockFormat enum)
    readonly property list<MenuItem> clockItems: [
        MenuItem {
            text: Tr.tr("Auto")
            value: ClockFormat.Auto
        },
        MenuItem {
            text: Tr.tr("12-hour")
            value: ClockFormat.TwelveHour
        },
        MenuItem {
            text: Tr.tr("24-hour")
            value: ClockFormat.TwentyFourHour
        }
    ]

    property var searchResults: []
    property bool searching: false
    property bool searchAttempted: false
    property string searchError: ""
    property int searchRequestId: 0

    function formatLocationLabel(item: var): string {
        const parts = [];
        if (item.name)
            parts.push(item.name);
        if (item.admin1 && item.admin1 !== item.name)
            parts.push(item.admin1);
        if (item.country)
            parts.push(item.country);
        return parts.join(", ");
    }

    function searchLocations(query: string): void {
        const trimmed = query.trim();
        if (trimmed.length < 2) {
            searchResults = [];
            searching = false;
            searchAttempted = false;
            searchError = "";
            return;
        }

        const reqId = ++searchRequestId;
        searching = true;
        searchError = "";

        const lang = Qt.locale().name.split("_")[0] || "en";
        const url = `https://geocoding-api.open-meteo.com/v1/search?name=${encodeURIComponent(trimmed)}&count=6&language=${encodeURIComponent(lang)}&format=json`;

        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            if (reqId !== root.searchRequestId)
                return;

            root.searching = false;
            root.searchAttempted = true;

            if (xhr.status >= 200 && xhr.status < 300) {
                try {
                    const data = JSON.parse(xhr.responseText);
                    root.searchResults = data.results ?? [];
                } catch (e) {
                    root.searchResults = [];
                    root.searchError = Tr.tr("Failed to parse location results");
                }
            } else {
                root.searchResults = [];
                root.searchError = Tr.tr("Location search failed (HTTP %1)").arg(xhr.status);
            }
        };
        xhr.open("GET", url);
        xhr.send();
    }

    function applyWeatherLocation(value: string): void {
        const trimmed = value.trim();
        GlobalConfig.services.weatherLocation = trimmed;
        if (!trimmed)
            Weather.loc = "";
        Weather.reload();
    }

    title: Tr.tr("Language & region")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Timer {
            id: searchDebounce

            interval: 350
            repeat: false
            onTriggered: root.searchLocations(locationField.text)
        }

        // Language
        SectionHeader {
            first: true
            text: Tr.tr("Language")
        }

        SelectRow {
            first: true
            last: true
            label: Tr.tr("UI language")
            subtext: Tr.tr("The language used in the shell UI")
            active: menuItems.find(i => i.modelData === Tr.language) ?? autoLang
            onSelected: item => {
                Tr.language = item.modelData ?? ""; // qmllint disable missing-property
            }

            menuItems: [autoLang, ...langItems.instances]

            MenuItem {
                id: autoLang

                text: Tr.tr("Auto")
            }

            Variants {
                id: langItems

                model: Tr.supportedLanguages

                MenuItem {
                    required property string modelData

                    text: {
                        const locale = Qt.locale(modelData);
                        return locale.name === "C" ? modelData : locale.nativeLanguageName || locale.name;
                    }
                }
            }
        }

        // Weather
        SectionHeader {
            text: Tr.tr("Weather")
        }

        ConnectedRect {
            first: true
            last: false
            Layout.fillWidth: true
            implicitHeight: activeWeatherLayout.implicitHeight + activeWeatherLayout.anchors.margins * 2

            RowLayout {
                id: activeWeatherLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    text: GlobalConfig.services.weatherLocation ? "location_on" : "my_location"
                    color: Colours.palette.primary
                    fontStyle: Tokens.font.icon.medium
                    fill: 1
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: Tr.tr("Active location")
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: {
                            const configured = GlobalConfig.services.weatherLocation;
                            if (configured)
                                return Weather.city ? Tr.tr("%1 (%2)").arg(Weather.city).arg(configured) : configured;
                            return Weather.city ? Tr.tr("Automatic (IP-based) — %1").arg(Weather.city) : Tr.tr("Automatic (IP-based)");
                        }
                        color: Colours.palette.outline
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                IconTextButton {
                    visible: Boolean(GlobalConfig.services.weatherLocation)
                    icon: "my_location"
                    text: Tr.tr("Auto")
                    type: TextButton.Tonal
                    onClicked: root.applyWeatherLocation("")
                }
            }
        }

        ConnectedRect {
            id: searchRow

            readonly property bool hasStatusOrResults: root.searchResults.length > 0 || root.searching || root.searchError !== "" || root.searchAttempted

            first: false
            last: !hasStatusOrResults
            Layout.fillWidth: true
            implicitHeight: searchLayout.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: searchLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: locationField

                    Layout.fillWidth: true
                    verticalPadding: Tokens.padding.small
                    leadingIcon: "search"
                    placeholderText: Tr.tr("Search city or enter lat,lon")

                    onTextEdited: {
                        if (text.trim().length < 2) {
                            searchDebounce.stop();
                            root.searchResults = [];
                            root.searching = false;
                            root.searchAttempted = false;
                            root.searchError = "";
                        } else {
                            searchDebounce.restart();
                        }
                    }

                    onAccepted: {
                        if (text.trim().length > 0) {
                            searchDebounce.stop();
                            root.applyWeatherLocation(text);
                            root.searchResults = [];
                            root.searchAttempted = false;
                            root.searchError = "";
                        }
                    }
                }

                IconButton {
                    visible: locationField.text.length > 0
                    icon: "close"
                    type: IconButton.Text
                    onClicked: {
                        searchDebounce.stop();
                        locationField.clear();
                        root.searchResults = [];
                        root.searching = false;
                        root.searchAttempted = false;
                        root.searchError = "";
                    }
                }

                IconButton {
                    visible: locationField.text.trim().length > 0
                    icon: "check"
                    type: IconButton.Tonal
                    onClicked: {
                        searchDebounce.stop();
                        root.applyWeatherLocation(locationField.text);
                        root.searchResults = [];
                        root.searchAttempted = false;
                        root.searchError = "";
                    }
                }
            }
        }

        ConnectedRect {
            visible: root.searchResults.length === 0 && (root.searching || root.searchError !== "" || root.searchAttempted)
            first: false
            last: true
            Layout.fillWidth: true
            implicitHeight: statusText.implicitHeight + Tokens.padding.medium * 2

            StyledText {
                id: statusText

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased

                text: root.searching ? Tr.tr("Searching locations…") : (root.searchError !== "" ? root.searchError : Tr.tr("No matching locations found"))
                color: root.searchError !== "" ? Colours.palette.error : Colours.palette.outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }
        }

        Repeater {
            model: root.searchResults

            RowButton {
                required property var modelData
                required property int index

                first: false
                last: index === root.searchResults.length - 1
                icon: "location_on"
                text: root.formatLocationLabel(modelData)
                subtext: `${Number(modelData.latitude).toFixed(4)}, ${Number(modelData.longitude).toFixed(4)}`
                trailingIcon: GlobalConfig.services.weatherLocation === `${modelData.latitude},${modelData.longitude}` ? "check" : ""
                onClicked: {
                    const coords = `${modelData.latitude},${modelData.longitude}`;
                    root.applyWeatherLocation(coords);
                    root.searchResults = [];
                    root.searchAttempted = false;
                    root.searchError = "";
                    locationField.clear();
                }
            }
        }

        // Units
        SectionHeader {
            text: Tr.tr("Units")
        }

        SelectRow {
            first: true
            label: Tr.tr("Temperature")
            subtext: Tr.tr("Units for weather temperatures")
            menuItems: root.tempItems
            active: root.tempItems.find(i => i.value === GlobalConfig.services.weatherUnits)
            onSelected: item => GlobalConfig.services.weatherUnits = item.value
        }

        SelectRow {
            label: Tr.tr("System temperatures")
            subtext: Tr.tr("Units for CPU and GPU temperatures")
            menuItems: root.tempItems
            active: root.tempItems.find(i => i.value === GlobalConfig.services.sensorUnits)
            onSelected: item => GlobalConfig.services.sensorUnits = item.value
        }

        SelectRow {
            last: true
            label: Tr.tr("Data sizes")
            subtext: Tr.tr("Units for data sizes and network speeds")
            menuItems: root.dataItems
            active: root.dataItems.find(i => i.value === GlobalConfig.services.dataUnits)
            onSelected: item => GlobalConfig.services.dataUnits = item.value
        }

        // Time & date
        SectionHeader {
            text: Tr.tr("Time & date")
        }

        SelectRow {
            first: true
            last: true
            label: Tr.tr("Clock format")
            subtext: Tr.tr("How times are shown across the shell")
            menuOnTop: true
            menuItems: root.clockItems
            active: root.clockItems.find(i => i.value === GlobalConfig.services.clockFormat)
            onSelected: item => GlobalConfig.services.clockFormat = item.value
        }
    }
}
