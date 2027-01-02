find_package(Qt6 REQUIRED COMPONENTS Test)

qt_add_executable(tst_audiocollector
    tst_audiocollector.cpp
    ../audiocollector.cpp
    ../service.cpp
)
target_link_libraries(tst_audiocollector PRIVATE
    Qt::Core
    Qt::Qml
    Qt::Test
    PkgConfig::Pipewire
    caelestia-util
)
add_test(NAME tst_audiocollector COMMAND tst_audiocollector)
set_tests_properties(tst_audiocollector PROPERTIES TIMEOUT 10)
