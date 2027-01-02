qml_module(caelestia-services
    URI Caelestia.Services
    SOURCES
        service.cpp
        serviceref.cpp
        beattracker.cpp
        audiocollector.cpp
        audioprovider.cpp
        cavaprovider.cpp
        tickingservice.cpp
        sensorslib.cpp
        cpu.cpp
        gpu.cpp
        memory.cpp
        diskinfo.cpp
        storage.cpp
        lyriccandidate.cpp
        lyrics.cpp
        sessionmanager.cpp
        networkusage.cpp
        hyprdevices.cpp
        hyprextras.cpp
        recorder.cpp
        Agenda/agendatypes.cpp
        Agenda/icalparser.cpp
        Agenda/todotxt.cpp
        Agenda/providers.cpp
        Agenda/secretstore.cpp
        Agenda/agendaservice.cpp
    LIBRARIES
        Qt::Concurrent
        Qt::DBus
        Qt::Network
        PkgConfig::Pipewire
        PkgConfig::Aubio
        PkgConfig::Cava
        Sensors::Sensors
        caelestia::caelestia
        caelestia-util
        caelestia-core
        caelestia-config
    DEPENDENCIES
        Caelestia
        Caelestia.Config
)

target_include_directories(caelestia-services PRIVATE Agenda)

if(Libsecret_FOUND)
    target_link_libraries(caelestia-services PRIVATE PkgConfig::Libsecret)
    target_compile_definitions(caelestia-services PRIVATE CAELESTIA_HAVE_LIBSECRET=1)
endif()
