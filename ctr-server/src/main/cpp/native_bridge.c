#include <jni.h>
#include <android/log.h>
#include <stdatomic.h>
#include <time.h>
#include <unistd.h>
#define LOG_TAG "PavoGasmoxHost"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)
int GasmoxServer_Start(int); void ServerState_Tick(void); int GasmoxServer_ActiveConnections(void); void GasmoxServer_Shutdown(void);
static atomic_int stopRequested=0, running=0, ready=0, activeConnections=0;
JNIEXPORT jint JNICALL Java_com_ale5is_pavotctrserver_NativeServer_runServer(JNIEnv*e,jclass c,jint port,jint idleSeconds){
 (void)e;(void)c;if(atomic_exchange(&running,1))return -1;atomic_store(&activeConnections,0);atomic_store(&ready,0);
 if(port<1||port>65535||idleSeconds<30){atomic_store(&running,0);return -2;}
 int result=GasmoxServer_Start(port);if(result){LOGE("GServer start failed: %d",result);atomic_store(&running,0);return -3;}
 atomic_store(&ready,1);LOGI("Listening UDP %d",port);time_t last=time(NULL);
 while(!atomic_load(&stopRequested)){ServerState_Tick();int n=GasmoxServer_ActiveConnections();atomic_store(&activeConnections,n);if(n>0)last=time(NULL);else if(difftime(time(NULL),last)>=idleSeconds)break;usleep(1000);}
 GasmoxServer_Shutdown();atomic_store(&ready,0);atomic_store(&activeConnections,0);atomic_store(&running,0);LOGI("Server stopped");return 0;
}
JNIEXPORT void JNICALL Java_com_ale5is_pavotctrserver_NativeServer_requestStop(JNIEnv*e,jclass c){(void)e;(void)c;atomic_store(&stopRequested,1);}
JNIEXPORT jint JNICALL Java_com_ale5is_pavotctrserver_NativeServer_getActiveConnections(JNIEnv*e,jclass c){(void)e;(void)c;return atomic_load(&activeConnections);}
JNIEXPORT jboolean JNICALL Java_com_ale5is_pavotctrserver_NativeServer_isRunning(JNIEnv*e,jclass c){(void)e;(void)c;return atomic_load(&running)?JNI_TRUE:JNI_FALSE;}

JNIEXPORT void JNICALL Java_com_ale5is_pavotctrserver_NativeServer_prepareStart(JNIEnv*e,jclass c){(void)e;(void)c;if(!atomic_load(&running))atomic_store(&stopRequested,0);}

JNIEXPORT jboolean JNICALL Java_com_ale5is_pavotctrserver_NativeServer_isReady(JNIEnv*e,jclass c){(void)e;(void)c;return atomic_load(&ready)?JNI_TRUE:JNI_FALSE;}
