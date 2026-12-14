#----------------------------------------------------------------
# Generated CMake target import file for configuration "Release".
#----------------------------------------------------------------

# Commands may need to know the format version.
set(CMAKE_IMPORT_FILE_VERSION 1)

# Import target "Shaderc::shaderc_shared" for configuration "Release"
set_property(TARGET Shaderc::shaderc_shared APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(Shaderc::shaderc_shared PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libshaderc_shared.so"
  IMPORTED_SONAME_RELEASE "libshaderc_shared.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS Shaderc::shaderc_shared )
list(APPEND _IMPORT_CHECK_FILES_FOR_Shaderc::shaderc_shared "${_IMPORT_PREFIX}/lib/libshaderc_shared.so" )

# Commands beyond this point should not need to know the version.
set(CMAKE_IMPORT_FILE_VERSION)
