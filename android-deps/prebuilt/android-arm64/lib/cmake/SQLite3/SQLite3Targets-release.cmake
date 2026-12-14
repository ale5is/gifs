#----------------------------------------------------------------
# Generated CMake target import file for configuration "Release".
#----------------------------------------------------------------

# Commands may need to know the format version.
set(CMAKE_IMPORT_FILE_VERSION 1)

# Import target "SQLite3::sqlite3-shared" for configuration "Release"
set_property(TARGET SQLite3::sqlite3-shared APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(SQLite3::sqlite3-shared PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libsqlite3.so"
  IMPORTED_SONAME_RELEASE "libsqlite3.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS SQLite3::sqlite3-shared )
list(APPEND _IMPORT_CHECK_FILES_FOR_SQLite3::sqlite3-shared "${_IMPORT_PREFIX}/lib/libsqlite3.so" )

# Commands beyond this point should not need to know the version.
set(CMAKE_IMPORT_FILE_VERSION)
