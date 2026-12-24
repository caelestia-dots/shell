find_package(Qt6 REQUIRED COMPONENTS Test)

qt_add_executable(tst_storage tst_storage.cpp)
target_link_libraries(tst_storage PRIVATE
    Qt::Core
    Qt::Qml
    Qt::Test
    caelestia-services
)
add_test(NAME tst_storage COMMAND tst_storage)
set_tests_properties(tst_storage PROPERTIES TIMEOUT 30)
