set(CMAKE_AUTOMOC ON)

add_executable(caelestia-agenda-tests
    tst_agenda.cpp
    ../src/Caelestia/Services/Agenda/agendatypes.cpp
    ../src/Caelestia/Services/Agenda/icalparser.cpp
    ../src/Caelestia/Services/Agenda/todotxt.cpp
    ../src/Caelestia/Services/Agenda/providers.cpp
    ../src/Caelestia/Services/Agenda/secretstore.cpp
)

target_include_directories(caelestia-agenda-tests PRIVATE
    ../src/Caelestia/Services
)

target_link_libraries(caelestia-agenda-tests PRIVATE
    Qt6::Test
    Qt6::Core
    Qt6::Network
)

add_test(NAME caelestia-agenda-tests COMMAND caelestia-agenda-tests)
