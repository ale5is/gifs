#include <android/log.h>
#include <algorithm>
#include <atomic>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cctype>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <ctime>
#include <exception>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#include <unistd.h>

#define WINDOWS_INCLUDE
#include "global.h"
#include <enet/enet.h>

namespace {
constexpr const char* LOG_TAG = "GasmoxianClient";
constexpr const char* GASMOXIAN_PUBLIC_HOST = "mednafen-peru2.ddns.net";
constexpr const char* GASMOXIAN_PUBLIC_IPV4 = "149.28.100.244";
constexpr enet_uint16 GASMOXIAN_PUBLIC_PORT = 54321;
constexpr const char* GASMOXIAN_US_HOST = "mednafen-us.ddns.net";
constexpr const char* GASMOXIAN_CHILE_HOST = "ctr.ryu7w7.xyz";
constexpr const char* GASMOXIAN_BRAZIL_HOST = "gasmoxbr.duckdns.org";
constexpr const char* GASMOXIAN_ASIA_HOST = "38.47.191.253";
std::atomic_bool g_client_running{false};
std::thread g_client_thread;
std::mutex g_thread_mutex;
// The game CPU and the ENet worker both touch the guest RAM/OnlineCTR overlay.
// Serialize those accesses; the worker drops this lock around blocking network
// waits so a DNS/connect timeout can never freeze emulation.
std::mutex g_guest_ram_mutex;
thread_local std::unique_lock<std::mutex>* g_current_ram_lock = nullptr;
std::mutex g_status_mutex;
std::string g_client_status = "stopped";
std::mutex g_config_mutex;
std::string g_private_server_host;
int g_private_server_port = 64001;
int g_network_mode = 1;
struct GameMemoryAddresses
{
	uint32_t loading_stage = 0;
	uint32_t gamepad_system = 0;
	uint32_t game_tracker = 0;
	uint32_t character_ids = 0;
	bool valid = false;
	const char* region_name = "unknown";
};
GameMemoryAddresses g_configured_game_addresses;
GameMemoryAddresses g_client_game_addresses;
bool g_send_failure_reported = false;

void UnlockGuestRamForNetworkWait()
{
	if (g_current_ram_lock && g_current_ram_lock->owns_lock())
		g_current_ram_lock->unlock();
}

bool LockGuestRamAfterNetworkWait()
{
	if (!g_current_ram_lock)
		return false;
	while (g_client_running.load())
	{
		if (g_current_ram_lock->try_lock())
		{
			if (g_client_running.load())
				return true;
			g_current_ram_lock->unlock();
			return false;
		}
		std::this_thread::sleep_for(std::chrono::milliseconds(1));
	}
	return false;
}

GameMemoryAddresses GetGameMemoryAddressesForRegion(int region)
{
	// Retail addresses from CTR-ModSDK/include/regionsEXE.h. GameTracker-relative
	// fields (gameMode1, cheats, numLaps, levelID and player pointers) retain
	// their struct offsets across the supported retail builds.
	switch (region)
	{
		case 1: // UsaRetail
			return {0x8008D0F8, 0x80096804, 0x80096B20, 0x80086E84, true, "NTSC-U"};
		case 2: // EurRetail (PAL)
			return {0x8008D490, 0x80096BB8, 0x80096ED8, 0x80087100, true, "PAL"};
		case 3: // JpnRetail
			return {0x80090504, 0x80099CB8, 0x80099FD8, 0x8008A184, true, "NTSC-J"};
		default:
			return {};
	}
}

size_t RamOffset(uint32_t address)
{
	return static_cast<size_t>(address & 0x00FFFFFFu);
}

std::string SanitizePlayerName(std::string value)
{
    std::string cleaned;
    for (char c : value)
    {
        if (cleaned.size() >= NAME_LEN)
            break;
        const bool valid = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
        if (valid)
            cleaned.push_back(c);
    }
    return cleaned.empty() ? "YourName" : cleaned;
}

void SetClientStatus(const char* status)
{
    std::lock_guard<std::mutex> lock(g_status_mutex);
    g_client_status = status ? status : "";
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "%s", g_client_status.c_str());
}

void SetClientStatusFmt(const char* fmt, ...)
{
    char buffer[256];
    va_list args;
    va_start(args, fmt);
    vsnprintf(buffer, sizeof(buffer), fmt, args);
    va_end(args);
    SetClientStatus(buffer);
}

#define printf(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define fprintf(stream, ...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

char* pBuf;
OnlineCTR* octr;
static_assert(offsetof(OnlineCTR, CurrState) == 0x00, "Gasmoxian CurrState offset changed");
static_assert(offsetof(OnlineCTR, IsBootedPS1) == 0x0C, "Gasmoxian IsBootedPS1 offset changed");
static_assert(offsetof(OnlineCTR, windowsClientSync) == 0x2C, "Gasmoxian windowsClientSync offset changed");
static_assert(offsetof(OnlineCTR, ver_psx) == 0x108, "Gasmoxian ver_psx offset changed");
static_assert(offsetof(OnlineCTR, readyToSend) == 0x13C, "Gasmoxian readyToSend offset changed");

int buttonPrev[8] = { 0 };
char name[100];
bool passwordSent = false;
bool lockengineandcharacter = false;
int prev_characterID = -1;
int prev_boolLockedIn = -1;
int prev_enginetype = -1;
int prev_boolLockedInEngine = -1;
int prev_warpclock = -1;
int prev_finishtimer = -1;
int sendwarpclock = 0;
int extralaps = 0;

ENetHost* clientHost;
ENetPeer* serverPeer;

enum GameModes {
	NORMAL = 0,
	ICY_TRACKS = 2,
	RETRO_FUELED = 5,
	DEMO_CAMERA = 8,
};

#ifdef __WINDOWS__
void usleep(__int64 usec);
#endif

struct Gamepad
{
	short unk_0;
	short unk_1;
	short stickLX;
	short stickLY;
	short stickLX_dontUse1;
	short stickLY_dontUse1;
	short stickRX;
	short stickRY;
	int buttonsHeldCurrFrame;
	int buttonsTapped;
	int buttonsReleased;
	int buttonsHeldPrevFrame;
};

bool IsValidPlayerIndex(int index)
{
	return index >= 0 && index < MAX_NUM_PLAYERS;
}

bool TryGetRemotePlayerSlot(int client_id, int* slot)
{
	if (!octr || !slot || !IsValidPlayerIndex(client_id) || !IsValidPlayerIndex(octr->DriverID) ||
		client_id == octr->DriverID)
		return false;

	const int mapped_slot = client_id < octr->DriverID ? client_id + 1 : client_id;
	if (!IsValidPlayerIndex(mapped_slot) || mapped_slot == 0)
		return false;

	*slot = mapped_slot;
	return true;
}

bool HasPacketSize(const ENetPacket* packet, size_t required_size)
{
	return packet && packet->data && packet->dataLength >= required_size;
}

bool IsRamRangeValid(uint32_t address, size_t length)
{
	// DuckStation maps an 8 MiB RAM window for this bridge (Bus::RAM_8MB_SIZE).
	constexpr size_t PSX_RAM_SIZE = 0x00800000;
	// GameTracker::drivers stores PSX KSEG0/KSEG1 pointers. Reject null, other
	// segments, misalignment, and ranges that escape the mapped 8 MiB RAM.
	if (!pBuf || address == 0 || (address & 0x3u) != 0)
		return false;
	const uint32_t segment = address & 0xFF000000u;
	if (segment != 0x80000000u && segment != 0xA0000000u)
		return false;
	const size_t offset = RamOffset(address);
	return offset != 0 && offset <= PSX_RAM_SIZE && length <= PSX_RAM_SIZE - offset;
}

bool ReadRamWord(uint32_t address, uint32_t* value)
{
	if (!value || !IsRamRangeValid(address, sizeof(*value)))
		return false;
	std::memcpy(value, &pBuf[RamOffset(address)], sizeof(*value));
	return true;
}

void sendToHost(const void* data, size_t size, enet_uint32 flags)
{
	if (!data || size == 0 || !clientHost || !serverPeer)
		return;

	ENetPacket* packet = enet_packet_create(data, size, flags);
	if (!packet)
	{
		if (!g_send_failure_reported)
			SetClientStatus("Client: could not allocate an outgoing network packet");
		g_send_failure_reported = true;
		return;
	}

	if (enet_peer_send(serverPeer, 0, packet) != 0)
	{
		// ENet takes ownership only when enet_peer_send succeeds.
		enet_packet_destroy(packet);
		if (!g_send_failure_reported)
			SetClientStatus("Client: failed to queue a network packet");
		g_send_failure_reported = true;
		return;
	}

	g_send_failure_reported = false;
}

void sendToHostUnreliable(const void* data, size_t size)
{
	sendToHost(data, size, ENET_PACKET_FLAG_UNSEQUENCED);
}

void sendToHostReliable(const void* data, size_t size)
{
	sendToHost(data, size, ENET_PACKET_FLAG_RELIABLE);
}

void ProcessReceiveEvent(ENetPacket* packet)
{
	if (!HasPacketSize(packet, sizeof(SG_Header)))
	{
		SetClientStatus("Client: discarded an empty or truncated server packet");
		return;
	}

	SG_Header* recvBuf = reinterpret_cast<SG_Header*>(packet->data);
	int slot = -1;

	//printf("received packet with type %i\n",((struct SG_Header*)recvBuf)->type);
	// switch will compile into a jmp table, no funcPtrs needed
	switch (recvBuf->type)
	{
		case SG_ROOMS:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageRooms)))
			{
				SetClientStatus("Client: discarded a truncated room-list packet");
				return;
			}
			SG_MessageRooms* r = reinterpret_cast<SG_MessageRooms*>(recvBuf);
			if (r->numRooms > 16)
			{
				SetClientStatus("Client: server sent an invalid room count");
				return;
			}

			octr->ver_pc = GASMOXIAN_VER;
			octr->ver_server = r->version;

			if (r->version != GASMOXIAN_VER)
			{
				SetClientStatusFmt("Client: Gasmoxian protocol mismatch: server=%d android=%d", r->version, GASMOXIAN_VER);
				octr->CurrState = LAUNCH_ERROR;
				return;
			}

			if (octr->ver_psx != GASMOXIAN_VER)
			{
				SetClientStatusFmt("Client: Gasmoxian PS1 patch mismatch: psx=%d android=%d", octr->ver_psx, GASMOXIAN_VER);
				octr->CurrState = LAUNCH_ERROR;
				return;
			}

			if (octr->CurrState == LAUNCH_ENTER_PASSWORD || octr->CurrState >= LOBBY_ASSIGN_ROLE)
				break;

			// reopen the room menu,
			// either first time getting rooms,
			// or refresh after joining refused
			octr->serverLockIn2 = 0;

			octr->numRooms = r->numRooms;

			octr->clientCount[0x0] = r->numClients01;
			octr->clientCount[0x1] = r->numClients02;
			octr->clientCount[0x2] = r->numClients03;
			octr->clientCount[0x3] = r->numClients04;
			octr->clientCount[0x4] = r->numClients05;
			octr->clientCount[0x5] = r->numClients06;
			octr->clientCount[0x6] = r->numClients07;
			octr->clientCount[0x7] = r->numClients08;
			octr->clientCount[0x8] = r->numClients09;
			octr->clientCount[0x9] = r->numClients10;
			octr->clientCount[0xa] = r->numClients11;
			octr->clientCount[0xb] = r->numClients12;
			octr->clientCount[0xc] = r->numClients13;
			octr->clientCount[0xd] = r->numClients14;
			octr->clientCount[0xe] = r->numClients15;
			octr->clientCount[0xf] = r->numClients16;

			break;
		}

		case SG_ROOMTYPE:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageRoomType)))
			{
				SetClientStatus("Client: discarded a truncated room-type packet");
				return;
			}
			SG_MessageRoomType* r = reinterpret_cast<SG_MessageRoomType*>(recvBuf);
			if (r->roomType > 2 || r->rTypeLocked > 1)
				return;
			octr->roomType = r->roomType;
			octr->rTypelocked = r->rTypeLocked;
			if (r->roomType == 2 && octr->rTypelocked == 0 && octr->CurrState == LAUNCH_PICK_ROOM)
			{
				passwordSent = false;
				octr->CurrState = LAUNCH_ENTER_PASSWORD;
			}
			break;
		}

		case SG_ROOMTYPE_REJECTED:
		{
			if (!HasPacketSize(packet, sizeof(SG_RoomTypeRejected)))
				return;
			SetClientStatus("Client: room type was rejected; returning to room list");
			octr->serverLockIn2 = 0;
			octr->roomType = 0;
			octr->rTypelocked = 0;
			octr->CurrState = LAUNCH_PICK_ROOM;
			break;
		}

		case SG_PASSWORD_REJECTED:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessagePasswordRejected)))
				return;
			SetClientStatus("Client: wrong private-room password; returning to room list");
			octr->serverLockIn2 = 0;
			octr->roomType = 0;
			octr->rTypelocked = 0;
			memset(&octr->passwordCharEntered, 0, sizeof(octr->passwordCharEntered));
			memset(&octr->roomPasswordSeq, 0, sizeof(octr->roomPasswordSeq));
			passwordSent = false;
			octr->CurrState = LAUNCH_PICK_ROOM;
			break;
		}

		// Assigned to room
		case SG_NEWCLIENT:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageClientStatus)))
			{
				SetClientStatus("Client: discarded a truncated player-assignment packet");
				return;
			}
			SG_MessageClientStatus* r = reinterpret_cast<SG_MessageClientStatus*>(recvBuf);
			if (!IsValidPlayerIndex(r->clientID) || r->numClientsTotal == 0 ||
				r->numClientsTotal > MAX_NUM_PLAYERS)
			{
				SetClientStatus("Client: server sent an invalid player assignment");
				return;
			}

			passwordSent = false;
			octr->DriverID = r->clientID;
			octr->NumDrivers = r->numClientsTotal;

			// offset 0x8
			octr->boolLockedInLap = 0;
			octr->boolLockedInLevel = 0;
			octr->boolLockedInEngine = 0;
			octr->boolLockedInSpecial = 0;
			octr->lapID = 0;
			octr->special = 0;
			octr->levelID = 0;
			octr->boolLockedInCharacter = 0;
			octr->numDriversEnded = 0;
			octr->finishracetimer = 0;
			octr->warpclock = 0;
			lockengineandcharacter = false;
			sendwarpclock = 0;
			prev_warpclock = octr->warpclock;
			prev_finishtimer = -1;
			extralaps = 0;

			memset(&octr->boolLockedInCharacters[0], 0, sizeof(octr->boolLockedInCharacters));
			memset(&octr->boolLockedInEnginee[0], 0, sizeof(octr->boolLockedInEnginee));
			memset(&octr->enginetype[0], 0, sizeof(octr->enginetype));
			memset(&octr->nameBuffer[0], 0, sizeof(octr->nameBuffer));
			memset(&octr->raceStats[0], 0, sizeof(octr->raceStats));
			memset(&octr->passwordCharEntered, 0, sizeof(octr->passwordCharEntered));
			memset(&octr->roomPasswordSeq, 0, sizeof(octr->roomPasswordSeq));

			// reply to server with your name
			memcpy(&octr->nameBuffer[0], &name, NAME_LEN);
			octr->nameBuffer[0][NAME_LEN] = '\0';

			CG_MessageName m = { 0 };
			m.type = CG_NAME;
			memcpy(&m.name[0], &name[0], sizeof(m.name));
			sendToHostReliable(&m, sizeof(CG_MessageName));

			// choose to get host menu or guest menu
			octr->CurrState = LOBBY_ASSIGN_ROLE;
			break;
		}

		case SG_NAME:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageName)))
			{
				SetClientStatus("Client: discarded a truncated player-name packet");
				return;
			}
			SG_MessageName* r = reinterpret_cast<SG_MessageName*>(recvBuf);

			int clientID = r->clientID;
			if (r->numClientsTotal == 0 || r->numClientsTotal > MAX_NUM_PLAYERS ||
				!TryGetRemotePlayerSlot(clientID, &slot))
				break;

			octr->NumDrivers = r->numClientsTotal;

			r->name[NAME_LEN] = '\0';

			memcpy(&octr->nameBuffer[slot], &r->name[0], NAME_LEN);

			// handle disconnection
			if (r->name[0] == 0)
			{
				// make this player hold SQUARE
				Gamepad* gamepad = (Gamepad*)&pBuf[RamOffset(g_client_game_addresses.gamepad_system +
					static_cast<uint32_t>(slot) * 0x50u)];
				gamepad->buttonsHeldCurrFrame = 0x20;
				gamepad->buttonsTapped = 0;
				gamepad->buttonsReleased = 0;
				gamepad->buttonsHeldPrevFrame = 0x20;
			}

			break;
		}

		case SG_TRACK:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageTrack)))
				return;
			SG_MessageTrack* r = reinterpret_cast<SG_MessageTrack*>(recvBuf);

			unsigned char numLaps = (r->lapID * 2) + 1;
			if (r->lapID >= 8)
				extralaps = 1;
			int lapValues[] = { 10, 15, 20, 25, 30, 35, 40, 50, 69, 80, 90, 127 };
			if (r->lapID >= 4 && r->lapID <= 15)
				numLaps = lapValues[r->lapID - 4];

			// set sdata->gGT->numLaps
			unsigned char* numLapsV = (unsigned char*)&pBuf[RamOffset(g_client_game_addresses.game_tracker + 0x1d33u)];
			*numLapsV = numLaps;

			octr->levelID = r->trackID;
			octr->CurrState = LOBBY_SPECIALPICK;
			break;
		}

		case SG_SPECIAL:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageSpecial)))
				return;
			SG_MessageSpecial* r = reinterpret_cast<SG_MessageSpecial*>(recvBuf);
			memcpy(octr->gamemodes, r->gamemodes, sizeof(r->gamemodes));
			octr->gamemodes[NORMAL] = true;
			int* cheats = (int*)&pBuf[RamOffset(g_client_game_addresses.game_tracker + 0x8u)];
			*cheats &= ~(0x100000 | 0x80000 | 0x400 | 0x80000 | 0x400000 | 0x8000000 | 0x10000);
			if (octr->gamemodes[ICY_TRACKS])
				*cheats |= 0x80000;
			if (octr->gamemodes[RETRO_FUELED])
				*cheats |= 0x100000;
			octr->CurrState = LOBBY_CHARACTER_PICK;
			break;
		}

		case SG_CHARACTER:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageCharacter)))
				return;
			SG_MessageCharacter* r = reinterpret_cast<SG_MessageCharacter*>(recvBuf);

			unsigned char clientID = r->clientID;
			unsigned char characterID = r->characterID;

			if (!TryGetRemotePlayerSlot(clientID, &slot)) break;

			short* characterIDV = (short*)&pBuf[RamOffset(g_client_game_addresses.character_ids +
				static_cast<uint32_t>(slot) * 2u)];
			*characterIDV = characterID;
			octr->boolLockedInCharacters[clientID] = r->boolLockedIn;

			break;
		}

		case SG_ENGINE:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageEngine)))
				return;
			SG_MessageEngine* r = reinterpret_cast<SG_MessageEngine*>(recvBuf);
			unsigned char clientID = r->clientID;
			unsigned char engineID = r->enginetype;
			if (!TryGetRemotePlayerSlot(clientID, &slot)) break;
			octr->enginetype[slot] = (engineID > 3) ? 3 : engineID;
			octr->boolLockedInEnginee[clientID] = r->boolLockedIn;
			break;
		}

		case SG_STARTLOADING:
		{
			if (!HasPacketSize(packet, sizeof(SG_Header))) return;
			// variable reuse, wait a few frames,
			// so screen updates with green names
			octr->CountPressX = 0;
			octr->CurrState = LOBBY_START_LOADING;

			break;
		}

		case SG_STARTRACE:
		{
			if (!HasPacketSize(packet, sizeof(SG_Header))) return;
			octr->CurrState = GAME_START_RACE;
			break;
		}

		case SG_RACEDATA:
		{
			if (!HasPacketSize(packet, sizeof(SG_EverythingKart)))
				return;
			if (octr->CurrState < GAME_WAIT_FOR_RACE)
				break;

			int sdata_Loading_stage = *(int*)&pBuf[RamOffset(g_client_game_addresses.loading_stage)];

			if (sdata_Loading_stage != -1)
				break;

			SG_EverythingKart* r = reinterpret_cast<SG_EverythingKart*>(recvBuf);

			int clientID = r->clientID;
			if (!TryGetRemotePlayerSlot(clientID, &slot)) break;

			int curr = r->buttonHold;

			// sneak L1/R1 into one byte,
			// remove Circle/L2

			if ((curr & 0x40) != 0)
			{
				curr &= ~(0x40);
				curr |= 0x400;
			}

			if ((curr & 0x80) != 0)
			{
				curr &= ~(0x80);
				curr |= 0x800;
			}

			int prev = buttonPrev[slot];

			// tapped
			int tap = ~prev & curr;

			// released
			int rel = prev & ~curr;

			Gamepad* gamepad = (Gamepad*)&pBuf[RamOffset(g_client_game_addresses.gamepad_system +
				static_cast<uint32_t>(slot) * 0x50u)];
			gamepad->buttonsHeldCurrFrame = curr;
			gamepad->buttonsTapped = tap;
			gamepad->buttonsReleased = rel;
			gamepad->buttonsHeldPrevFrame = prev;

			// In this order: Up, Down, Left, Right
			if ((gamepad->buttonsHeldCurrFrame & 1) != 0) gamepad->stickLY = 0;
			else if ((gamepad->buttonsHeldCurrFrame & 2) != 0) gamepad->stickLY = 0xFF;
			else gamepad->stickLY = 0x80;

			if ((gamepad->buttonsHeldCurrFrame & 4) != 0) gamepad->stickLX = 0;
			else if ((gamepad->buttonsHeldCurrFrame & 8) != 0) gamepad->stickLX = 0xFF;
			else gamepad->stickLX = 0x80;

			buttonPrev[slot] = curr;

			uint32_t player_address = 0;
			const uint32_t driver_entry_address = g_client_game_addresses.game_tracker + 0x24ECu +
				static_cast<uint32_t>(slot) * 4u;
			if (!ReadRamWord(driver_entry_address, &player_address) || !IsRamRangeValid(player_address, 0x3e4))
			{
				SetClientStatus("Client: ignored race data with an invalid player RAM pointer");
				break;
			}
			const size_t psxPtr = RamOffset(player_address);

			// lossless compression, bottom byte is never used,
			// cause psx renders with 3 bytes, and top byte
			// is never used due to world scale (just pure luck)
			int* x = (int*)&pBuf[psxPtr + 0x2d4];
			int* y = (int*)&pBuf[psxPtr + 0x2d8];
			int* z = (int*)&pBuf[psxPtr + 0x2dc];
			*x = ((int)r->posX) * 256;
			*y = ((int)r->posY) * 256;
			*z = ((int)r->posZ) * 256;

			int angle =
				(r->kartRot1) |
				(r->kartRot2 << 5);
			angle &= 0xfff;

			short* ang = (short*)&pBuf[psxPtr + 0x39a];
			*ang = (short)angle;

			// keep setting to 200,
			// and if !boolReserves, let it fall to zero
			if (r->boolReserves)
			{
				short* reserv = (short*)&pBuf[psxPtr + 0x3e2];
				*reserv = 200;
			}

			short* wumpa = (short*)&pBuf[psxPtr + 0x30];
			*wumpa = r->wumpa;

			break;
		}

		case SG_WEAPON:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageWeapon)))
				return;
			SG_MessageWeapon* r = reinterpret_cast<SG_MessageWeapon*>(recvBuf);

			int clientID = r->clientID;
			if (!TryGetRemotePlayerSlot(clientID, &slot)) break;

			octr->Shoot[slot].boolNow = 1;
			octr->Shoot[slot].Weapon = r->weapon;
			octr->Shoot[slot].boolJuiced = r->juiced;
			octr->Shoot[slot].flags = r->flags;
			break;
		}

		case SG_WARPCLOCK:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageWarpclock))) return;
			SG_MessageWarpclock* r = reinterpret_cast<SG_MessageWarpclock*>(recvBuf);
			prev_warpclock = r->warpclock;
			if (octr->warpclock != prev_warpclock)
				octr->warpclock = r->warpclock;
			break;
		}

		case SG_FINISHTIMER:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageFinishTimer))) return;
			SG_MessageFinishTimer* r = reinterpret_cast<SG_MessageFinishTimer*>(recvBuf);
			if (r->finishracetimer != prev_finishtimer)
			{
				octr->finishracetimer = r->finishracetimer;
				prev_finishtimer = octr->finishracetimer;
			}
			break;
		}

		case SG_ENDRACE:
		{
			if (!HasPacketSize(packet, sizeof(SG_MessageEndRace)))
				return;
			SG_MessageEndRace* r = reinterpret_cast<SG_MessageEndRace*>(recvBuf);

			int clientID = r->clientID;
			if (!TryGetRemotePlayerSlot(clientID, &slot) || octr->numDriversEnded >= MAX_NUM_PLAYERS)
				break;

			// make this player hold SQUARE
			Gamepad* gamepad = (Gamepad*)&pBuf[RamOffset(g_client_game_addresses.gamepad_system +
				static_cast<uint32_t>(slot) * 0x50u)];
			gamepad->buttonsHeldCurrFrame = 0x20;
			gamepad->buttonsTapped = 0;
			gamepad->buttonsReleased = 0;
			gamepad->buttonsHeldPrevFrame = 0x20;

			octr->raceStats[octr->numDriversEnded].slot = slot;
			memcpy(&octr->raceStats[octr->numDriversEnded].finalTime, &r->courseTime, sizeof(r->courseTime));
			memcpy(&octr->raceStats[octr->numDriversEnded].bestLap, &r->lapTime, sizeof(r->lapTime));
			octr->numDriversEnded++;
			break;
		}

	default:
		break;
	}

}

void ProcessNewMessages()
{
	ENetEvent event;

	if (clientHost == 0)
		return;

	bool disconnect_host = false;
	int service_result = 0;
	while ((service_result = enet_host_service(clientHost, &event, 0)) > 0)
	{
		switch (event.type)
		{
		case ENET_EVENT_TYPE_RECEIVE:
			ProcessReceiveEvent(event.packet);
			enet_packet_destroy(event.packet);
			break;

		case ENET_EVENT_TYPE_DISCONNECT:
			// command prompt reset
			SetClientStatus("Client: Server disconnected; choose another server");

			// to go the lobby browser
			octr->CurrState = -1;
			serverPeer = nullptr;
			octr->boolClientBusy = 0;
			octr->serverLockIn1 = 0;
			octr->serverLockIn2 = 0;
			disconnect_host = true;
			break;

		default:
			break;
		}
		if (disconnect_host)
			break;
	}

	if (service_result < 0)
	{
		SetClientStatus("Client: ENet failed while servicing the server connection");
		disconnect_host = true;
		if (octr)
		{
			octr->CurrState = -1;
			octr->boolClientBusy = 0;
			octr->serverLockIn1 = 0;
			octr->serverLockIn2 = 0;
		}
	}

	if (disconnect_host)
	{
		serverPeer = nullptr;
		if (clientHost)
		{
			enet_host_destroy(clientHost);
			clientHost = nullptr;
		}
	}
}

[[maybe_unused]] void PrintBanner(char show_name)
{
	printf("    ____        ___            ________________ \n");
	printf("   / __ \\____  / (_)___  ___  / ____/_  __/ __ \\\n");
	printf("  / / / / __ \\/ / / __ \\/ _ \\/ /     / / / /_/ /\n");
	printf(" / /_/ / / / / / / / / /  __/ /___  / / / _, _/ \n");
	printf(" \\____/_/ /_/_/_/_/ /_/\\___/\\____/ /_/ /_/ |_|  \n\n");

	printf(" Gasmoxian Client (press CTRL + C to quit)\n Build %s (%s)\n\n", __DATE__, __TIME__);

	if (show_name == true) printf(" Welcome to Gasmoxian %s!\n", name);
}

// The original desktop spinner writes on every client tick. On Android printf
// maps to logcat, so that produced hundreds of log entries per second without
// any user-visible value; connection progress is exposed through client status.
void StartAnimation() {}
void StopAnimation() {}

void DisconSELECT()
{
	int hold = *(int*)&pBuf[RamOffset(g_client_game_addresses.gamepad_system + 0x10u)];

	if ((hold & 0x2000) != 0)
	{
		// Sleep() triggers server timeout
		// just in case client isnt disconnected
		StopAnimation();
		printf("Client: Disconnected (ID: DSELECT)...  ");
			if (serverPeer)
				enet_peer_disconnect_now(serverPeer, 0);
			serverPeer = nullptr;
			if (clientHost)
			{
				enet_host_destroy(clientHost);
				clientHost = nullptr;
			}

		octr->autoRetryJoinRoomIndex = -1;
		// to go the lobby browser
		octr->CurrState = -1;
		return;
	}
}

[[maybe_unused]] void ClearInputBuffer()
{
	int c;

	while ((c = getchar()) != '\n' && c != EOF);
}

void StatePC_Launch_EnterPID()
{
	// if client connected to DuckStation
	// before game booted, wait for boot
	if (!octr->IsBootedPS1)
		return;

	SetClientStatus("Client: Waiting to connect to a server");
	octr->CurrState = LAUNCH_PICK_SERVER;
}

[[maybe_unused]] void printUntilPeriod(const char* str)
{
	int i = 0;

	// loop through each character in the string
	while (str[i] != '\0')
	{
		// break the loop if a period is found
		if (str[i] == '.') break;

		// print the character
		putchar(toupper(str[i]));
		i++;
	}
}

int StaticServerID = 0;
[[maybe_unused]] int StaticRoomID = 0;

struct ServerEndpoint
{
	const char* host;
	enet_uint16 port;
};

bool SameEndpoint(const ServerEndpoint& a, const char* host, enet_uint16 port)
{
	return a.port == port && strcmp(a.host, host) == 0;
}

void AppendEndpoint(std::vector<ServerEndpoint>& endpoints, const char* host, enet_uint16 port)
{
	for (const ServerEndpoint& endpoint : endpoints)
	{
		if (SameEndpoint(endpoint, host, port))
			return;
	}
	endpoints.push_back({host, port});
}

bool WaitForConnectKeepingPs1Alive(ENetHost* host, ENetEvent* event, int total_ms,
	char* failure_reason, size_t failure_reason_size)
{
	const auto deadline = std::chrono::steady_clock::now() + std::chrono::milliseconds(std::max(0, total_ms));
	while (g_client_running.load())
	{
		const auto now = std::chrono::steady_clock::now();
		if (now >= deadline)
			break;
		const auto remaining_ms = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now).count();
		const enet_uint32 service_timeout = static_cast<enet_uint32>(std::clamp<long long>(remaining_ms, 1LL, 100LL));

		if (octr)
		{
			octr->windowsClientSync++;
			octr->lastWindowsClientSync = octr->windowsClientSync;
			octr->frames_unsynced = 0;
			if (octr->CurrState == LAUNCH_ENTER_PID)
				octr->CurrState = LAUNCH_PICK_SERVER;
		}
		UnlockGuestRamForNetworkWait();
		const int service_result = enet_host_service(host, event, service_timeout);
		if (!LockGuestRamAfterNetworkWait())
			return false;
		if (service_result < 0)
		{
				if (failure_reason && failure_reason_size > 0)
					snprintf(failure_reason, failure_reason_size, "Client: ENet failed during connection setup");
				SetClientStatus(failure_reason && failure_reason_size > 0
					? failure_reason : "Client: ENet failed during connection setup");
			return false;
		}
		if (service_result > 0)
		{
			if (event->type == ENET_EVENT_TYPE_CONNECT)
				return true;
			if (event->type == ENET_EVENT_TYPE_DISCONNECT)
			{
					if (failure_reason && failure_reason_size > 0)
						snprintf(failure_reason, failure_reason_size, "Client: server rejected or closed the connection");
					SetClientStatus(failure_reason && failure_reason_size > 0
						? failure_reason : "Client: server rejected or closed the connection");
				return false;
			}
			if (event->type == ENET_EVENT_TYPE_RECEIVE && event->packet)
				enet_packet_destroy(event->packet);
		}
	}
	return false;
}

void StatePC_Launch_PickServer()
{
	ENetAddress addr;
	static char dns_string[128] = { 0 };
	static char localServer;

	// local server
	char ip[100];

	// quit if disconnected, but not loaded
	// back into the selection screen yet
	int gGT_levelID = *(int*)&pBuf[RamOffset(g_client_game_addresses.game_tracker + 0x1a10u)];

	// must be in cutscene level to see country selector
	if (gGT_levelID != LOBBY_LEVEL_ID)
		return;

	// quit if in loading screen (force-reconnect)
	int sdata_Loading_stage = *(int*)&pBuf[RamOffset(g_client_game_addresses.loading_stage)];

	if (sdata_Loading_stage != -1)
		return;

	if (serverPeer != 0)
	{
		//when it dc's it ends up here. Either this is causing the enet dc or the client is bugged to call this function again when it shouldn't
		printf("Disconnecting from old server...\n");
		enet_peer_disconnect_now(serverPeer, 0);
		serverPeer = nullptr;
	}
	if (clientHost)
	{
		enet_host_destroy(clientHost);
		clientHost = nullptr;
	}

	// return now if the server selection hasn't been selected yet
	if (octr->serverLockIn1 == 0)
		return;

	// === Now Selecting Country ===
	//instead of octr, maybe do a separate variable.
	const int selected_country = octr->serverCountry;
	octr->serverLockIn1 = 0;
	octr->serverLockIn2 = 0;
	octr->boolClientBusy = 1;
	octr->lastWindowsClientSync = octr->windowsClientSync;
	octr->frames_unsynced = 0;
	StaticServerID = selected_country;
	localServer = false;
	SetClientStatusFmt("Client: selected Gasmoxian server option %d; probing in the background", selected_country);

	const bool private_selected = (selected_country == 5 || selected_country == 7);
	if (private_selected)
	{
		std::string host;
		int configured_port = 64001;
		{
			std::lock_guard<std::mutex> lock(g_config_mutex);
			host = g_private_server_host;
			configured_port = g_private_server_port;
		}
		if (host.empty())
		{
			SetClientStatus("Private server selected, but no private server is saved in the launcher");
			octr->serverLockIn1 = 0;
			octr->boolClientBusy = 0;
			octr->frames_unsynced = 0;
			return;
		}
		snprintf(dns_string, sizeof(dns_string), "%s", host.c_str());
		addr.port = static_cast<enet_uint16>(configured_port > 0 ? configured_port : 64001);
		localServer = true;
		snprintf(ip, sizeof(ip), "%s", host.c_str());
	}
	else
	{
		switch (selected_country)
		{
			case 1:
				snprintf(dns_string, sizeof(dns_string), "%s", GASMOXIAN_US_HOST);
				addr.port = 54321;
				break;
			case 2:
				snprintf(dns_string, sizeof(dns_string), "%s", GASMOXIAN_CHILE_HOST);
				addr.port = 5727;
				break;
			case 3:
				snprintf(dns_string, sizeof(dns_string), "%s", GASMOXIAN_BRAZIL_HOST);
				addr.port = 5029;
				break;
			case 4:
				snprintf(dns_string, sizeof(dns_string), "%s", GASMOXIAN_ASIA_HOST);
				addr.port = 7777;
				break;
			case 0:
			default:
				snprintf(dns_string, sizeof(dns_string), "%s", GASMOXIAN_PUBLIC_HOST);
				addr.port = GASMOXIAN_PUBLIC_PORT;
				break;
		}
		localServer = false;
	}

	ENetEvent event;
	char connected = false;
	char last_connect_failure[256] = { 0 };
	std::vector<ServerEndpoint> endpoints_to_try;
	if (localServer)
		endpoints_to_try.push_back({ip, addr.port});
	else
	{
		AppendEndpoint(endpoints_to_try, dns_string, addr.port);
		if (selected_country == 0)
			AppendEndpoint(endpoints_to_try, GASMOXIAN_PUBLIC_IPV4, GASMOXIAN_PUBLIC_PORT);
	}
	if (endpoints_to_try.empty())
		endpoints_to_try.push_back({dns_string, addr.port});

	for (const ServerEndpoint& endpoint : endpoints_to_try)
	{
		last_connect_failure[0] = '\0';
		StopAnimation();
		printf("Client: Attempting to connect to \"%s:%d\" (ID: %d)...  ", endpoint.host, endpoint.port, StaticServerID);
		SetClientStatusFmt("Client: probing %s:%d", endpoint.host, endpoint.port);

		clientHost = enet_host_create(NULL /* create a client host */,
			1 /* only allow 1 outgoing connection */,
			2 /* allow up 2 channels to be used, 0 and 1 */,
			0 /* assume any amount of incoming bandwidth */,
			0 /* assume any amount of outgoing bandwidth */);

		if (clientHost == NULL)
		{
			fprintf(stderr, "Error: Failed to create an ENet client host!\n");
				snprintf(last_connect_failure, sizeof(last_connect_failure),
					"Client: could not create an ENet client host");
				SetClientStatus(last_connect_failure);
			break;
		}

		UnlockGuestRamForNetworkWait();
		const int dns_result = enet_address_set_host(&addr, endpoint.host);
		if (!LockGuestRamAfterNetworkWait() || !g_client_running.load())
			return;
		if (dns_result != 0)
		{
				snprintf(last_connect_failure, sizeof(last_connect_failure),
					"Client: DNS failed for %s", endpoint.host);
				SetClientStatus(last_connect_failure);
			enet_host_destroy(clientHost);
			clientHost = nullptr;
			if (octr)
			{
				octr->windowsClientSync++;
				octr->lastWindowsClientSync = octr->windowsClientSync;
				octr->frames_unsynced = 0;
			}
			continue;
		}
		addr.port = endpoint.port;
		// Match the current Gasmoxian PC client's three 3-second connection
		// attempts. Reset the peer between attempts so a refused/expired peer
		// cannot poison the next mobile retry.
		constexpr int max_connect_attempts = 3;
		constexpr int connect_timeout_ms = 3000;
		for (int attempt = 0; attempt < max_connect_attempts && !connected; ++attempt)
		{
			last_connect_failure[0] = '\0';
			serverPeer = enet_host_connect(clientHost, &addr, 2, 0);
			if (serverPeer == NULL)
			{
				snprintf(last_connect_failure, sizeof(last_connect_failure),
					"Client: ENet could not allocate a peer for %s:%d", endpoint.host, endpoint.port);
				SetClientStatus(last_connect_failure);
				break;
			}

			if (WaitForConnectKeepingPs1Alive(clientHost, &event, connect_timeout_ms,
				last_connect_failure, sizeof(last_connect_failure)))
			{
				// Keep the same peer timeout policy as the official Gasmoxian client.
				enet_peer_timeout(serverPeer, 1000000, 1000000, 5000);
				StopAnimation();
				printf("Client: Successfully connected!  ");
				SetClientStatusFmt("Client: connected to %s:%d", endpoint.host, endpoint.port);
				connected = true;
				g_send_failure_reported = false;
				break;
			}
			if (!g_client_running.load())
				return;
			if (last_connect_failure[0] == '\0')
				snprintf(last_connect_failure, sizeof(last_connect_failure),
					"Client: ENet handshake timed out at %s:%d after %d ms",
					endpoint.host, endpoint.port, connect_timeout_ms);

			StopAnimation();
			printf("Error: Failed to connect to %s:%d (attempt %d/%d)...  ",
				endpoint.host, endpoint.port, attempt + 1, max_connect_attempts);
			enet_peer_reset(serverPeer);
			serverPeer = nullptr;
			if (attempt + 1 < max_connect_attempts)
				SetClientStatusFmt("Client: retrying %s:%d (%d/%d)",
					endpoint.host, endpoint.port, attempt + 2, max_connect_attempts);
		}
		if (connected)
			break;
		if (clientHost)
		{
			enet_host_destroy(clientHost);
			clientHost = nullptr;
		}
	}

	if (!connected)
	{
		if (last_connect_failure[0] == '\0')
			snprintf(last_connect_failure, sizeof(last_connect_failure),
				"Client: unable to connect to the selected Gasmoxian server");
		SetClientStatus(last_connect_failure);
		if (serverPeer)
		{
			enet_peer_reset(serverPeer);
			serverPeer = nullptr;
		}
		if (clientHost)
		{
			enet_host_destroy(clientHost);
			clientHost = nullptr;
		}
		octr->serverLockIn1 = 0;
		octr->serverLockIn2 = 0;
		octr->CurrState = LAUNCH_PICK_SERVER;
		octr->boolClientBusy = 0;
		octr->lastWindowsClientSync = octr->windowsClientSync;
		octr->frames_unsynced = 0;
		return;
	}

	octr->DriverID = -1;
	octr->CurrState = LAUNCH_PICK_ROOM;
	octr->boolClientBusy = 0;
	octr->lastWindowsClientSync = octr->windowsClientSync;
	octr->frames_unsynced = 0;
}

void StatePC_Launch_Error()
{
	// do nothing
}

int connAttempt = 0;
int countFrame = 0;
void StatePC_Launch_PickRoom()
{
	countFrame++;
	if (countFrame == 60) // match Gasmoxian PC client room refresh cadence
	{
		countFrame = 0;

		// send junk data,
		// this triggers server response
		CG_MessageRoom mr;
		mr.type = CG_JOINROOM;
		mr.room = 0xFF;

		sendToHostReliable(&mr, sizeof(CG_MessageRoom));
	}

	// wait for room to be chosen
	if (!octr->serverLockIn2)
	{
		connAttempt = 0;
		return;
	}

	// dont send CG_JoinRoom twice
	if (connAttempt == 1)
		return;

	connAttempt = 1;

	CG_MessageRoom mr;
	mr.type = CG_JOINROOM;
	mr.room = octr->serverRoom;
	octr->autoRetryJoinRoomIndex = -1;

	sendToHostReliable(&mr, sizeof(CG_MessageRoom));
}

void StatePC_Launch_EnterPassword()
{
	if (passwordSent)
		return;

	countFrame++;
	if (countFrame >= 60)
	{
		countFrame = 0;
		if (serverPeer)
			enet_peer_ping(serverPeer);
	}

	if (octr->passwordCharEntered[7] == 0)
		return;

	CG_MessagePassword msg = { 0 };
	msg.type = CG_PASSWORD;
	memcpy(msg.seq, octr->roomPasswordSeq, sizeof(msg.seq));
	sendToHostReliable(&msg, sizeof(CG_MessagePassword));
	passwordSent = true;
	SetClientStatus("Client: sent Gasmoxian room password");
}

void StatePC_Lobby_AssignRole()
{
	connAttempt = 0;
	countFrame = 0;

	if (octr->DriverID > 0)
		return;
	if (octr->rTypelocked == 0)
		return;

	if (octr->roomType == 2)
	{
		CG_MessageRoomTypePassword msg = { 0 };
		msg.type = CG_ROOMTYPE;
		msg.roomType = 2;
		msg.rTypeLocked = octr->rTypelocked;
		memcpy(msg.seq, octr->roomPasswordSeq, sizeof(msg.seq));
		sendToHostReliable(&msg, sizeof(CG_MessageRoomTypePassword));
	}
	else
	{
		CG_MessageRoomType msg = { 0 };
		msg.type = CG_ROOMTYPE;
		msg.roomType = octr->roomType;
		msg.rTypeLocked = octr->rTypelocked;
		sendToHostReliable(&msg, sizeof(CG_MessageRoomType));
	}
}

void StatePC_Lobby_HostTrackPick()
{
	// boolLockedInLap gets set after
	// boolLockedInLevel already sets
	if (!octr->boolLockedInLap) return;

	SetClientStatus("Client: Sending track to the server");

	CG_MessageTrack mt = { 0 };
	mt.type = CG_TRACK;

	mt.trackID = octr->levelID;
	mt.lapID = octr->lapID;

	unsigned char numLaps = (mt.lapID * 2) + 1;
	int lapValues[] = { 10, 15, 20, 25, 30, 35, 40, 50, 69, 80, 90, 127 };
	if (mt.lapID >= 4 && mt.lapID <= 15)
		numLaps = lapValues[mt.lapID - 4];

	// sdata->gGT->numLaps
	unsigned char* numLapsV = (unsigned char*)&pBuf[RamOffset(g_client_game_addresses.game_tracker + 0x1d33u)];
	*numLapsV = numLaps;

	sendToHostReliable(&mt, sizeof(CG_MessageTrack));

	octr->CurrState = LOBBY_SPECIALPICK;
}

void StatePC_Lobby_SpecialPick()
{
	if (!octr->boolLockedInSpecial)
		return;

	struct {
		unsigned char type : 4;
		unsigned char padding : 4;
		bool gamemodes[18];
	} msg = { 0 };
	msg.type = CG_SPECIAL;
	memcpy(msg.gamemodes, octr->gamemodes, sizeof(msg.gamemodes));
	msg.gamemodes[NORMAL] = true;
	sendToHostReliable(&msg, sizeof(msg));
	octr->CurrState = LOBBY_CHARACTER_PICK;
}

void StatePC_Lobby_GuestTrackWait()
{
	prev_characterID = -1;
	prev_boolLockedIn = -1;
	prev_enginetype = -1;
	prev_boolLockedInEngine = -1;
}

void StatePC_Lobby_CharacterPick()
{
	CG_MessageCharacter mc = { 0 };
	mc.type = CG_CHARACTER;

	// data.characterIDs[0]
	char* characterID = (char*)&pBuf[RamOffset(g_client_game_addresses.character_ids)];
	mc.characterID = *characterID;

	mc.boolLockedIn = octr->boolLockedInCharacters[octr->DriverID];

	if (
		(prev_characterID != mc.characterID) ||
		(prev_boolLockedIn != mc.boolLockedIn)
		)
	{
		prev_characterID = mc.characterID;
		prev_boolLockedIn = mc.boolLockedIn;

		sendToHostReliable(&mc, sizeof(CG_MessageCharacter));
	}

	if (mc.boolLockedIn == 1)
	{
		octr->CurrState = LOBBY_ENGINEPICK;
	}
}

void StatePC_Lobby_EnginePick()
{
	CG_MessageEngine mc = { 0 };
	mc.type = CG_ENGINE;
	mc.enginetype = octr->enginetype[0];
	mc.boolLockedIn = octr->boolLockedInEnginee[octr->DriverID];

	if ((prev_enginetype != mc.enginetype) || (prev_boolLockedInEngine != mc.boolLockedIn))
	{
		prev_enginetype = mc.enginetype;
		prev_boolLockedInEngine = mc.boolLockedIn;
		sendToHostReliable(&mc, sizeof(CG_MessageEngine));
	}

	if (mc.boolLockedIn == 1)
	{
		lockengineandcharacter = false;
		octr->CurrState = LOBBY_WAIT_FOR_LOADING;
	}
}

void StatePC_Lobby_WaitForLoading()
{
	// if recv message to start loading,
	// change state to StartLoading,
	// this check happens in ProcessNewMessages
}

int boolAlreadySent_StartRace = 0;
int boolAlreadySent_EndRace = 0;

void StatePC_Lobby_StartLoading()
{
	boolAlreadySent_StartRace = 0;
	boolAlreadySent_EndRace = 0;
}

void SendEverything()
{
	CG_EverythingKart cg = { 0 };
	cg.type = CG_RACEDATA;

	// === Position ===
	int hold = *(int*)&pBuf[RamOffset(g_client_game_addresses.gamepad_system + 0x10u)];

	// lossless compression, bottom byte is never used,
	// cause psx renders with 3 bytes, and top byte
	// is never used due to world scale (just pure luck)

	// ignore Circle/L2
	hold &= ~(0xC0);

	// put L1/R1 into one byte
	if ((hold & 0x400) != 0) hold |= 0x40;
	if ((hold & 0x800) != 0) hold |= 0x80;

	cg.buttonHold = (unsigned char)hold;

	// === Position ===
	uint32_t player_address = 0;
	if (!ReadRamWord(g_client_game_addresses.game_tracker + 0x24ECu, &player_address) ||
		!IsRamRangeValid(player_address, 0x3e4))
		return;
	const size_t psxPtr = RamOffset(player_address);

	// lossless compression, bottom byte is never used,
	// cause psx renders with 3 bytes, and top byte
	// is never used due to world scale (just pure luck)
	cg.posX = (short)(*(int*)&pBuf[psxPtr + 0x2d4] / 256);
	cg.posY = (short)(*(int*)&pBuf[psxPtr + 0x2d8] / 256);
	cg.posZ = (short)(*(int*)&pBuf[psxPtr + 0x2dc] / 256);

	// === Direction Faced ===
	// driver->0x39a (direction facing)
	unsigned short angle = *(unsigned short*)&pBuf[psxPtr + 0x39a];
	angle &= 0xfff;

	unsigned char angleBit5 = angle & 0x1f;
	unsigned char angleTop8 = angle >> 5;
	cg.kartRot1 = angleBit5;
	cg.kartRot2 = angleTop8;

	char wumpa = *(unsigned char*)&pBuf[psxPtr + 0x30];
	cg.wumpa = wumpa;

	// must be read as unsigned, even though game uses signed,
	// has to do with infinite reserves when the number is negative
	unsigned short reserves = *(unsigned short*)&pBuf[psxPtr + 0x3e2];
	cg.boolReserves = (reserves > 200);

	// TO DO: No Fire Level yet

	sendToHostUnreliable(&cg, sizeof(CG_EverythingKart));

	if (octr->Shoot[0].boolNow == 1)
	{
		octr->Shoot[0].boolNow = 0;

		CG_MessageWeapon w = { 0 };

		w.type = CG_WEAPON;
		w.weapon = octr->Shoot[0].Weapon;
		w.juiced = octr->Shoot[0].boolJuiced;
		w.flags = octr->Shoot[0].flags;

		sendToHostReliable(&w, sizeof(CG_MessageWeapon));
	}
}

void StatePC_Game_WaitForRace()
{
	int gGT_gameMode1 = *(int*)&pBuf[RamOffset(g_client_game_addresses.game_tracker)];

	if (
		// only send once
		(!boolAlreadySent_StartRace) &&

		// after camera fly-in is done
		((gGT_gameMode1 & 0x40) == 0)
		)
	{
		SetClientStatus("Client: Online race in progress");
		boolAlreadySent_StartRace = 1;

		CG_Header cg = { 0 };
		cg.type = CG_STARTRACE;

		sendToHostReliable(&cg, sizeof(CG_Header));
	}

	SendEverything();
}

void StatePC_Game_StartRace()
{
	SendEverything();

}

clock_t timeStart;
void StatePC_Game_EndRace()
{
	if (!boolAlreadySent_EndRace)
	{
			uint32_t player_address = 0;
			constexpr size_t END_RACE_DRIVER_BYTES = DRIVER_BESTLAP_OFFSET + sizeof(int);
			if (!ReadRamWord(g_client_game_addresses.game_tracker + 0x24ECu, &player_address) ||
				!IsRamRangeValid(player_address, END_RACE_DRIVER_BYTES))
		{
			SetClientStatus("Client: cannot send finish data because the player RAM pointer is invalid");
			return;
		}
			const size_t psxPtr = RamOffset(player_address);
		boolAlreadySent_EndRace = 1;

		CG_MessageEndRace cg = { 0 };
		cg.type = CG_ENDRACE;

		int courseTime = *(int*)&pBuf[psxPtr + DRIVER_COURSE_OFFSET];
		int bestLapTime = *(int*)&pBuf[psxPtr + DRIVER_BESTLAP_OFFSET];

		memcpy(&cg.courseTime, &courseTime, sizeof(cg.courseTime));
		memcpy(&cg.lapTime, &bestLapTime, sizeof(cg.courseTime));

		sendToHostReliable(&cg, sizeof(CG_MessageEndRace));

		// end race for yourself
		if (octr->numDriversEnded < MAX_NUM_PLAYERS)
		{
			octr->raceStats[octr->numDriversEnded].slot = 0;
			octr->raceStats[octr->numDriversEnded].finalTime = courseTime;
			octr->raceStats[octr->numDriversEnded].bestLap = bestLapTime;
			octr->numDriversEnded++;
		}

		// if you finished last
		timeStart = clock();
	}

	int numDead = 0;

	for (int i = 0; i < octr->NumDrivers; i++)
	{
		if (octr->nameBuffer[i][0] == 0)
			numDead++; //what is this used for?
	}
	(void)numDead;
}

void (*ClientState[]) () = {
	StatePC_Launch_EnterPID,		// 0
	StatePC_Launch_PickServer,		// 1
	StatePC_Launch_PickRoom,		// 2
	StatePC_Launch_Error,			// 3
	StatePC_Launch_EnterPassword,	// 4
	StatePC_Lobby_AssignRole,		// 5
	StatePC_Lobby_HostTrackPick,		// 6
	StatePC_Lobby_SpecialPick,		// 7
	StatePC_Lobby_GuestTrackWait,	// 8
	StatePC_Lobby_CharacterPick,		// 9
	StatePC_Lobby_EnginePick,		// 10
	StatePC_Lobby_WaitForLoading,	// 11
	StatePC_Lobby_StartLoading,		// 12
	StatePC_Game_WaitForRace,		// 13
	StatePC_Game_StartRace,			// 14
	StatePC_Game_EndRace			// 15
};



void FrameStallAndroid()
{
    // Preserve the Android port's original startup cadence: before the
    // server picker it deliberately polled every 1 ms instead of blocking
    // on the Windows client's per-frame readyToSend handshake. Blocking in
    // these launch states can stop windowsClientSync before the attach.
    if (!LockGuestRamAfterNetworkWait())
        return;
    if (!octr)
    {
        UnlockGuestRamForNetworkWait();
        return;
    }
    if (octr->CurrState <= LAUNCH_PICK_SERVER)
    {
        octr->readyToSend = 0;
        UnlockGuestRamForNetworkWait();
        usleep(1000);
        return;
    }
    UnlockGuestRamForNetworkWait();

    // Once the room/lobby flow begins, use the same per-frame handshake as
    // the official Windows client: wait for MainFrame_GameLogic and consume
    // exactly one readyToSend signal. Reacquire the existing client lock via
    // the helpers; do not create a second lock on the same mutex.
    auto next_sync_diagnostic = std::chrono::steady_clock::now() + std::chrono::seconds(3);
    while (g_client_running.load())
    {
        if (!LockGuestRamAfterNetworkWait())
            return;
        if (!octr)
        {
            UnlockGuestRamForNetworkWait();
            return;
        }

        if (octr->ver_psx != GASMOXIAN_VER)
        {
            UnlockGuestRamForNetworkWait();
            usleep(16000);
            return;
        }

        const bool frame_ready = octr->readyToSend != 0;
        if (frame_ready)
            octr->readyToSend = 0;
        const int current_state = octr->CurrState;
        const unsigned int booted = static_cast<unsigned int>(octr->IsBootedPS1);
        const int patch_version = octr->ver_psx;
        UnlockGuestRamForNetworkWait();

        if (frame_ready)
            return;

        if (std::chrono::steady_clock::now() >= next_sync_diagnostic)
        {
            SetClientStatusFmt("Client: waiting for PS1 frame sync (state=%d boot=%u patch=%d)",
                current_state, booted, patch_version);
            next_sync_diagnostic = std::chrono::steady_clock::now() + std::chrono::seconds(3);
        }

        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
}

void AndroidClientMain(char* ram, std::string player_name)
{
    std::unique_lock<std::mutex> ram_lock(g_guest_ram_mutex, std::defer_lock);
    while (g_client_running.load() && !ram_lock.try_lock())
        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    if (!ram_lock.owns_lock())
    {
        g_client_running.store(false);
        return;
    }
    if (!g_client_running.load())
    {
        ram_lock.unlock();
        return;
    }
    g_current_ram_lock = &ram_lock;
    pBuf = ram;
    if (!pBuf)
    {
        g_current_ram_lock = nullptr;
        ram_lock.unlock();
        SetClientStatus("Client: DuckStation RAM is unavailable");
        g_client_running.store(false);
        return;
    }

    memset(name, 0, sizeof(name));
    player_name = SanitizePlayerName(player_name);
    snprintf(name, sizeof(name), "%s", player_name.c_str());
    name[NAME_LEN] = 0;

    octr = reinterpret_cast<OnlineCTR*>(&pBuf[0x8000C000 & 0xffffff]);
    octr->autoRetryJoinRoomIndex = -1;

    if (enet_initialize() != 0)
    {
        g_current_ram_lock = nullptr;
        ram_lock.unlock();
        SetClientStatus("Client: Failed to initialize ENet");
        g_client_running.store(false);
        return;
    }

    ram_lock.unlock();
    bool logged_boot_sync = false;
    bool logged_patch_mismatch = false;
    auto next_boot_diagnostic = std::chrono::steady_clock::time_point::min();
    while (g_client_running.load())
    {
        while (g_client_running.load() && !ram_lock.try_lock())
            std::this_thread::sleep_for(std::chrono::milliseconds(1));
        if (!ram_lock.owns_lock())
            break;
        if (!g_client_running.load())
        {
            ram_lock.unlock();
            break;
        }
        octr->windowsClientSync++;
        if (!octr->IsBootedPS1 && std::chrono::steady_clock::now() >= next_boot_diagnostic)
        {
            SetClientStatusFmt("Client: waiting for PS1 Gasmoxian attach (state=%d boot=%u patch=%d sync=%d)",
                octr->CurrState, static_cast<unsigned int>(octr->IsBootedPS1), octr->ver_psx,
                static_cast<int>(static_cast<unsigned char>(octr->windowsClientSync)));
            next_boot_diagnostic = std::chrono::steady_clock::now() + std::chrono::seconds(3);
        }
        if (octr->IsBootedPS1 && octr->ver_psx != GASMOXIAN_VER && !logged_patch_mismatch)
        {
            SetClientStatusFmt("Client: outdated Gasmoxian game patch (PS1 version %d; required %d). Update the patch.",
                octr->ver_psx, GASMOXIAN_VER);
            logged_patch_mismatch = true;
        }
        if (octr->IsBootedPS1 && octr->ver_psx == GASMOXIAN_VER
                && octr->CurrState == LAUNCH_ENTER_PID)
        {
            octr->lastWindowsClientSync = octr->windowsClientSync;
            octr->frames_unsynced = 0;
            octr->CurrState = LAUNCH_PICK_SERVER;
            if (!logged_boot_sync)
            {
                SetClientStatus("Client: Android client attached; opening server selection");
                logged_boot_sync = true;
            }
        }

        if (octr->CurrState >= LAUNCH_PICK_ROOM)
            DisconSELECT();

        StartAnimation();

        if (octr->CurrState >= 0 && octr->CurrState < NUM_STATES)
            ClientState[octr->CurrState]();

        // A blocking DNS/connect wait may abandon the RAM lock when shutdown
        // is requested. Do not process packets or unlock a lock we no longer own.
        if (!ram_lock.owns_lock() || !g_client_running.load())
        {
            if (ram_lock.owns_lock())
                ram_lock.unlock();
            break;
        }

        ProcessNewMessages();
        ram_lock.unlock();
        FrameStallAndroid();
    }

    g_current_ram_lock = nullptr;

    if (serverPeer)
    {
        enet_peer_disconnect_now(serverPeer, 0);
        serverPeer = nullptr;
    }
    if (clientHost)
    {
        enet_host_destroy(clientHost);
        clientHost = nullptr;
    }
    enet_deinitialize();
    SetClientStatus("Client: stopped");
}

} // namespace

extern "C" void OnlineCtrClientLockGuestRam()
{
	g_guest_ram_mutex.lock();
}

extern "C" void OnlineCtrClientUnlockGuestRam()
{
	g_guest_ram_mutex.unlock();
}

extern "C" void OnlineCtrClientStart(char* ram, const char* player_name)
{
    std::lock_guard<std::mutex> thread_lock(g_thread_mutex);
    if (g_client_running.load())
        return;
    if (g_client_thread.joinable())
        g_client_thread.join();
    {
        std::lock_guard<std::mutex> config_lock(g_config_mutex);
        g_client_game_addresses = g_configured_game_addresses;
    }
    if (!g_client_game_addresses.valid)
    {
        SetClientStatus("Client: online mode is unavailable for this CTR ROM region");
        return;
    }
    if (!ram)
    {
        SetClientStatus("Client: cannot start without game RAM");
        return;
    }
    g_client_running.store(true);
    try
    {
        g_client_thread = std::thread(AndroidClientMain, ram, std::string(player_name ? player_name : "Player"));
    }
    catch (const std::exception& exception)
    {
        g_client_running.store(false);
        SetClientStatusFmt("Client: failed to start worker thread: %s", exception.what());
    }
}

extern "C" void OnlineCtrClientConfigure(const char* private_server_host, int private_server_port, int network_mode,
                                          int game_region)
{
    const GameMemoryAddresses addresses = GetGameMemoryAddressesForRegion(game_region);
    std::string configured_host;
    int configured_port = 64001;
    {
        std::lock_guard<std::mutex> lock(g_config_mutex);
        g_private_server_host = private_server_host ? private_server_host : "";
        g_private_server_port = (private_server_port > 0 && private_server_port <= 65535) ? private_server_port : 64001;
        g_network_mode = network_mode;
        g_configured_game_addresses = addresses;
        configured_host = g_private_server_host;
        configured_port = g_private_server_port;
    }
    if (!addresses.valid)
        SetClientStatus("Client: online mode is unavailable for this CTR ROM region");
    else if (!configured_host.empty())
        SetClientStatusFmt("Client: private server configured: %s:%d (%s)", configured_host.c_str(), configured_port,
                           addresses.region_name);
    else
        SetClientStatusFmt("Client: configured for %s", addresses.region_name);
}

extern "C" void OnlineCtrClientStop()
{
    std::lock_guard<std::mutex> thread_lock(g_thread_mutex);
    g_client_running.store(false);
    if (g_client_thread.joinable())
    {
        if (g_client_thread.get_id() != std::this_thread::get_id())
            g_client_thread.join();
    }
}

extern "C" void OnlineCtrClientCopyStatus(char* buffer, unsigned int buffer_size)
{
    if (!buffer || buffer_size == 0)
        return;
    std::lock_guard<std::mutex> lock(g_status_mutex);
    snprintf(buffer, buffer_size, "%s", g_client_status.c_str());
}
