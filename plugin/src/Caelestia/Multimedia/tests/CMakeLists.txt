enable_testing()
find_package(Qt6 REQUIRED COMPONENTS Test)

qt_add_executable(tst_visualanalyser tst_visualanalyser.cpp)
target_compile_definitions(tst_visualanalyser PRIVATE QML_IMPORT_DIR="${QT_QML_OUTPUT_DIRECTORY}")
target_link_libraries(tst_visualanalyser PRIVATE Qt::Test Qt::Quick)
add_dependencies(tst_visualanalyser caelestia-multimediaplugin)

add_test(NAME tst_visualanalyser COMMAND tst_visualanalyser)
