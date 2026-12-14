#----------------------------------------------------------------
# Generated CMake target import file for configuration "Release".
#----------------------------------------------------------------

# Commands may need to know the format version.
set(CMAKE_IMPORT_FILE_VERSION 1)

# Import target "harfbuzz::harfbuzz" for configuration "Release"
set_property(TARGET harfbuzz::harfbuzz APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(harfbuzz::harfbuzz PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libharfbuzz.so"
  IMPORTED_SONAME_RELEASE "libharfbuzz.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS harfbuzz::harfbuzz )
list(APPEND _IMPORT_CHECK_FILES_FOR_harfbuzz::harfbuzz "${_IMPORT_PREFIX}/lib/libharfbuzz.so" )

# Import target "harfbuzz::harfbuzz-subset" for configuration "Release"
set_property(TARGET harfbuzz::harfbuzz-subset APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(harfbuzz::harfbuzz-subset PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libharfbuzz-subset.so"
  IMPORTED_SONAME_RELEASE "libharfbuzz-subset.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS harfbuzz::harfbuzz-subset )
list(APPEND _IMPORT_CHECK_FILES_FOR_harfbuzz::harfbuzz-subset "${_IMPORT_PREFIX}/lib/libharfbuzz-subset.so" )

# Import target "harfbuzz::harfbuzz-raster" for configuration "Release"
set_property(TARGET harfbuzz::harfbuzz-raster APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(harfbuzz::harfbuzz-raster PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libharfbuzz-raster.so"
  IMPORTED_SONAME_RELEASE "libharfbuzz-raster.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS harfbuzz::harfbuzz-raster )
list(APPEND _IMPORT_CHECK_FILES_FOR_harfbuzz::harfbuzz-raster "${_IMPORT_PREFIX}/lib/libharfbuzz-raster.so" )

# Import target "harfbuzz::harfbuzz-vector" for configuration "Release"
set_property(TARGET harfbuzz::harfbuzz-vector APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(harfbuzz::harfbuzz-vector PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libharfbuzz-vector.so"
  IMPORTED_SONAME_RELEASE "libharfbuzz-vector.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS harfbuzz::harfbuzz-vector )
list(APPEND _IMPORT_CHECK_FILES_FOR_harfbuzz::harfbuzz-vector "${_IMPORT_PREFIX}/lib/libharfbuzz-vector.so" )

# Import target "harfbuzz::harfbuzz-gpu" for configuration "Release"
set_property(TARGET harfbuzz::harfbuzz-gpu APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(harfbuzz::harfbuzz-gpu PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libharfbuzz-gpu.so"
  IMPORTED_SONAME_RELEASE "libharfbuzz-gpu.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS harfbuzz::harfbuzz-gpu )
list(APPEND _IMPORT_CHECK_FILES_FOR_harfbuzz::harfbuzz-gpu "${_IMPORT_PREFIX}/lib/libharfbuzz-gpu.so" )

# Commands beyond this point should not need to know the version.
set(CMAKE_IMPORT_FILE_VERSION)
