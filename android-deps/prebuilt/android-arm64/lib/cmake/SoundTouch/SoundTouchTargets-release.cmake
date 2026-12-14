#----------------------------------------------------------------
# Generated CMake target import file for configuration "Release".
#----------------------------------------------------------------

# Commands may need to know the format version.
set(CMAKE_IMPORT_FILE_VERSION 1)

# Import target "SoundTouch::SoundTouchDLL" for configuration "Release"
set_property(TARGET SoundTouch::SoundTouchDLL APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
set_target_properties(SoundTouch::SoundTouchDLL PROPERTIES
  IMPORTED_LOCATION_RELEASE "${_IMPORT_PREFIX}/lib/libsoundtouch.so"
  IMPORTED_SONAME_RELEASE "libsoundtouch.so"
  )

list(APPEND _IMPORT_CHECK_TARGETS SoundTouch::SoundTouchDLL )
list(APPEND _IMPORT_CHECK_FILES_FOR_SoundTouch::SoundTouchDLL "${_IMPORT_PREFIX}/lib/libsoundtouch.so" )

# Commands beyond this point should not need to know the version.
set(CMAKE_IMPORT_FILE_VERSION)
