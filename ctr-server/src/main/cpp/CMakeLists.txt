cmake_minimum_required(VERSION 3.22.1)
project(pavo_gasmox_android C)
include(FetchContent)

# Pin both the Gasmoxian implementation and its ENet submodule.
FetchContent_Declare(gasmoxian
  GIT_REPOSITORY https://github.com/kkv0n/Penguin-MODSK.git
  GIT_TAG 27726063fc6a7ba1259f8141387df33d9d448e79
  GIT_SHALLOW FALSE
  GIT_SUBMODULES externals/enet
  GIT_SUBMODULES_RECURSE TRUE)
FetchContent_GetProperties(gasmoxian)
if(NOT gasmoxian_POPULATED)
  FetchContent_Populate(gasmoxian)
endif()

set(ENET_BUILD_SHARED OFF CACHE BOOL "" FORCE)
add_subdirectory(${gasmoxian_SOURCE_DIR}/externals/enet ${CMAKE_CURRENT_BINARY_DIR}/enet)

set(GSERVER ${gasmoxian_SOURCE_DIR}/mods/Windows/Gasmoxian/Network_PC/GServer/GASMOX_SV.c)
set(GSERVER2 ${gasmoxian_SOURCE_DIR}/mods/Windows/Gasmoxian/Network_PC/GServer/GASMOX_SV2.c)
file(READ "${GSERVER}" SERVER_SOURCE)
file(READ "${GSERVER2}" SERVER2_SOURCE)
string(PREPEND SERVER2_SOURCE "#include <enet/enet.h>\n#include <stdio.h>\n#include <stdlib.h>\n#include <time.h>\n")

# Make the upstream server portable to Android's NDK.
string(REPLACE "#include \"malloc.h\"" "#include <stdlib.h>\n#include <stdint.h>\n#include <string.h>\n#include <sys/time.h>\n#include <time.h>\n#include <unistd.h>" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "#include \"../../../../../decompile/General/AltMods/Gasmoxian/global.h\"" "#include \"${gasmoxian_SOURCE_DIR}/decompile/General/AltMods/Gasmoxian/global.h\"" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "((unsigned int)ri - (unsigned int)&roomInfos[0])" "((uintptr_t)ri - (uintptr_t)&roomInfos[0])" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "((unsigned int)pri - (unsigned int)&roomInfos[0])" "((uintptr_t)pri - (uintptr_t)&roomInfos[0])" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "#pragma comment (lib, \"Ws2_32.lib\")" "" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "void PrintTime();" "void PrintTime();\nvoid ResetPeerLPL(void);\nint CountPeerLPL(void);" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "printf(stderr, \"Failed to initialize ENet!\\n\");" "fprintf(stderr, \"Failed to initialize ENet!\\n\");" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "atexit(enet_deinitialize);" "#ifndef GASMOX_ANDROID_EMBEDDED\n\t\tatexit(enet_deinitialize);\n#endif" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "exit(EXIT_FAILURE);" "return 1;" SERVER_SOURCE "${SERVER_SOURCE}")
string(REPLACE "printf(\"Ready on port %d\\n\", port);" "printf(\"Ready on port %d\\n\", port);\n\t\treturn 0;" SERVER_SOURCE "${SERVER_SOURCE}")
string(FIND "${SERVER_SOURCE}" "int main(int argc, char** argv)" MAIN_POS)
if(MAIN_POS LESS 0)
  message(FATAL_ERROR "Could not find Gasmoxian GServer main()")
endif()
string(SUBSTRING "${SERVER_SOURCE}" 0 ${MAIN_POS} SERVER_SOURCE)
string(APPEND SERVER_SOURCE "
int GasmoxServer_Start(int port) {
  char portText[8]; snprintf(portText, sizeof(portText), \"%d\", port);
  char *argv[] = { \"gasmox_srv\", \"--port\", portText, NULL };
  memset(roomInfos, 0, sizeof(roomInfos));
  int result = ServerState_FirstBoot(3, argv);
  if (result != 0) {
    if (server != NULL) { enet_host_destroy(server); server = NULL; }
    ResetPeerLPL(); memset(roomInfos, 0, sizeof(roomInfos)); enet_deinitialize();
  }
  return result;
}
int GasmoxServer_ActiveConnections(void) { return CountPeerLPL(); }
void GasmoxServer_Shutdown(void) {
  if (server != NULL) { enet_host_flush(server); enet_host_destroy(server); server = NULL; }
  ResetPeerLPL(); memset(roomInfos, 0, sizeof(roomInfos)); enet_deinitialize();
}
")

string(REPLACE "#include \"malloc.h\"" "#include <stdlib.h>" SERVER2_SOURCE "${SERVER2_SOURCE}")
string(REPLACE "typedef ENetPeer;" "" SERVER2_SOURCE "${SERVER2_SOURCE}")
string(REPLACE "printf(buffer);" "printf(\"%s\", buffer);" SERVER2_SOURCE "${SERVER2_SOURCE}")
string(APPEND SERVER2_SOURCE "
int CountPeerLPL(void) {
  int count = 0; struct LoosePeerList *current = lplHead;
  while (current != NULL) { count++; current = current->next; }
  return count;
}
void ResetPeerLPL(void) {
  struct LoosePeerList *current = lplHead;
  while (current != NULL) { struct LoosePeerList *next = current->next; free(current); current = next; }
  lplHead = NULL;
}
")

set(GENERATED_DIR ${CMAKE_CURRENT_BINARY_DIR}/gasmoxian)
file(MAKE_DIRECTORY ${GENERATED_DIR})
file(WRITE ${GENERATED_DIR}/GASMOX_SV.c "${SERVER_SOURCE}")
file(WRITE ${GENERATED_DIR}/GASMOX_SV2.c "${SERVER2_SOURCE}")

add_library(pavo_gasmox SHARED native_bridge.c ${GENERATED_DIR}/GASMOX_SV.c ${GENERATED_DIR}/GASMOX_SV2.c)
target_compile_features(pavo_gasmox PRIVATE c_std_11)
target_compile_definitions(pavo_gasmox PRIVATE GASMOX_ANDROID_EMBEDDED=1)
target_include_directories(pavo_gasmox PRIVATE ${gasmoxian_SOURCE_DIR}/externals/enet/include)
target_link_libraries(pavo_gasmox PRIVATE enet log)
