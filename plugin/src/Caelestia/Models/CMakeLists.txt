qml_module(caelestia-models
    URI Caelestia.Models
    SOURCES
        fileshelfmodel.cpp
        filesystemmodel.cpp
        appdb.cpp
    LIBRARIES
        Qt::Gui
        Qt::Multimedia
        Qt::Concurrent
        Qt::Sql
)
