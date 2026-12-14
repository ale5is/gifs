#----------------------------------------------------------------
# Generated CMake target import file for configuration "Release".
#----------------------------------------------------------------

# Commands may need to know the format version.
set(CMAKE_IMPORT_FILE_VERSION 1)

# Import target "plutosvg::plutosvg" for configuration "Release"
set_property(TARGET plutosvg::plutosvg APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(plutosvg::plutosvg PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libplutosvg.so"
  IMPORTED_SONAME_RELEASE "libplutosvg.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS plutosvg::plutosvg )
list(APPEND _IMPORT_CHECK_FILES_FOR_plutosvg::plutosvg "${_IMPORT_PREFIX}/lib/libplutosvg.so" )

# Commands beyond this point should not need to know the version.
set(CMAKE_IMPORT_FILE_VERSION)
