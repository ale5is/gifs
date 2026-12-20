#define WIN32_LEAN_AND_MEAN
#include <windows.h>

#ifndef _WINSOCK_DEPRECATED_NO_WARNINGS
#define _WINSOCK_DEPRECATED_NO_WARNINGS
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <Psapi.h>
#include <time.h>
#include <atomic>
//#include <chrono>
//#include <thread>
#pragma comment (lib, "Ws2_32.lib")
#pragma comment (lib, "Mswsock.lib")
#pragma comment (lib, "AdvApi32.lib")

#define WINDOWS_INCLUDE
#include "../../../../../decompile/General/AltMods/Gasmoxian/global.h"
#include <enet/enet.h>

enum GAME_MODES {
	NORMAL = 0,
	MIRROR = 1,
	ICY_TRACKS = 2,
	ITEMLESS = 3,
	MOON_MODE = 4,
	RETRO_FUELED = 5,
	FIRST_PERSON = 6,
	BOSS_RACE = 7,
	DEMO_CAMERA = 8,
	N_VERTED = 9,
	SHORTCUTLESS = 10,
	NIGHT = 11,
	DARKNESS = 12,
	ITEM_CHAOS = 13,
	SURVIVAL = 14,
	SURVIVAL_TIMER = 15,
	VANILLA_ITEMS = 16,
	WALL_DRIVE = 17
	
};

const char* special_name[] = {
    "Normal Mode",
    "Mirror Mode",
    "Icy Tracks",
    "Itemless",
    "Moon Mode",
    "Retro Fueled",
    "First person",
    "Boss Race",
    "Demo Camera",
    "N. Verted",
    "Shortcutless",
    "Night Mode",
    "Darkness Mode",
    "Item Chaos",
    "Survival",
    "Survival Timer",
	"Vanilla Items",
	"Wall Drive"
};

double timeStart;
double warpclockdelay;
clock_t  squaredelay [MAX_NUM_PLAYERS];

static bool passwordSent = false;

char* pBuf;
OnlineCTR* octr;

int buttonPrev[8] = { 0 };
unsigned char name[100];

ENetHost* clientHost;
ENetPeer* serverPeer;

#ifdef __WINDOWS__
void usleep(__int64 usec);
#endif

double timers[2];

double getTimeInSeconds() {
	LARGE_INTEGER frequency;
	LARGE_INTEGER currentTime;
	QueryPerformanceFrequency(&frequency);  
	QueryPerformanceCounter(&currentTime);   
	return static_cast<double>(currentTime.QuadPart) / frequency.QuadPart;
}

std::atomic<bool> lockengineandcharacter(false);
int prev_warpclock = -1;
int prev_special = -1;
int prev_finishtimer = -1;
int alreadysended = 0;
int sendwarpclock = 0;
int extralaps = 0;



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

void sendToHostUnreliable(const void* data, size_t size) {
	ENetPacket* packet = enet_packet_create(data, size, ENET_PACKET_FLAG_UNSEQUENCED);
	enet_peer_send(serverPeer, 0, packet); // To do: have a look at the channels, maybe we want to use them better to categorize messages
}

void sendToHostReliable(const void* data, size_t size) {
	ENetPacket* packet = enet_packet_create(data, size, ENET_PACKET_FLAG_RELIABLE);
	enet_peer_send(serverPeer, 0, packet); // To do: have a look at the channels, maybe we want to use them better to categorize messages
}

void ProcessReceiveEvent(ENetPacket* packet)
{
	SG_Header* recvBuf = reinterpret_cast<SG_Header*>(packet->data);
	int slot;

	//printf("received packet with type %i\n",((struct SG_Header*)recvBuf)->type);
	// switch will compile into a jmp table, no funcPtrs needed
	switch (recvBuf->type)
	{
		case SG_ROOMS:
		{
			SG_MessageRooms* r = reinterpret_cast<SG_MessageRooms*>(recvBuf);

			octr->ver_pc = GASMOXIAN_VER;
			octr->ver_server = r->version;

				if (r->version != GASMOXIAN_VER)
				{
					octr->CurrState = LAUNCH_ERROR;
					return;
				}

			if (octr->ver_psx != GASMOXIAN_VER)
			{
				octr->CurrState = LAUNCH_ERROR;
				return;
			}

			if (octr->CurrState == LAUNCH_ENTER_PASSWORD ||
				octr->CurrState >= LOBBY_ASSIGN_ROLE)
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
			SG_MessageRoomType* r = reinterpret_cast<SG_MessageRoomType*>(recvBuf);
			octr->roomType = r->roomType;

			// Solo entrar al estado de contraseña si venimos del menú de salas.
			// Si ya mandamos la contraseña (passwordSent=true) o estamos
			// en otro estado, este SG_ROOMTYPE es solo informativo (de WelcomeNewClient).
			if (r->roomType == 2 && octr->rTypelocked == 0
				&& octr->CurrState == LAUNCH_PICK_ROOM)
			{
				passwordSent = false;
				octr->CurrState = LAUNCH_ENTER_PASSWORD;
			}
			break;
		}

		case SG_PASSWORD_REJECTED:
		{
			StopAnimation();
			printf("\nClient: Wrong password. Returning to room list.\n");
			enet_peer_disconnect_now(serverPeer, 0);
			serverPeer = 0;
			octr->roomType = 0;
			octr->rTypelocked = 0;
			lockengineandcharacter = false;
			octr->autoRetryJoinRoomIndex = -1;
			memset(&octr->passwordCharEntered, 0, sizeof(octr->passwordCharEntered));
			memset(&octr->roomPasswordSeq, 0, sizeof(octr->roomPasswordSeq));
			passwordSent = false;
			octr->CurrState = LAUNCH_PICK_ROOM; // ← no -1, sino LAUNCH_PICK_ROOM
			// para que el PS1 vuelva al menú de salas
			break;
		}
		// Assigned to room
		case SG_NEWCLIENT:
		{
			SG_MessageClientStatus* r = reinterpret_cast<SG_MessageClientStatus*>(recvBuf);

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
			alreadysended = 0;
			sendwarpclock = 0;
			prev_warpclock = octr->warpclock;
			prev_special = -1;
			prev_finishtimer = -1;
			extralaps = 0;



			if (octr->serverRoom == 15)
			{
				printf("\n EASTER EGG: SAFFI FIRE UNLOCKED IN THIS ROOM \n");
			}

			memset(&octr->boolLockedInCharacters[0], 0, sizeof(octr->boolLockedInCharacters));
			memset(&squaredelay[0], 0, sizeof(squaredelay));
			memset(&octr->boolLockedInEnginee[0], 0, sizeof(octr->boolLockedInEnginee));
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
			SG_MessageName* r = reinterpret_cast<SG_MessageName*>(recvBuf);

			int clientID = r->clientID;
			if (clientID == octr->DriverID) break;
			if (clientID < octr->DriverID) slot = clientID + 1;
			if (clientID > octr->DriverID) slot = clientID;

			octr->NumDrivers = r->numClientsTotal;

			r->name[NAME_LEN] = '\0';

			memcpy(&octr->nameBuffer[slot], &r->name[0], NAME_LEN);

			// handle disconnection //if not in race all players should hold square to avoid bugs
			if (r->name[0] == 0 || octr->CurrState <= LOBBY_WAIT_FOR_LOADING)
			{
				// make this player hold SQUARE
				Gamepad* gamepad = (Gamepad*)&pBuf[(0x80096804 + (slot * 0x50)) & 0xffffff];
				gamepad->buttonsHeldCurrFrame = 0x20;
				gamepad->buttonsTapped = 0;
				gamepad->buttonsReleased = 0;
				gamepad->buttonsHeldPrevFrame = 0x20;
			}

			break;
		}

		case SG_TRACK:
		{
			SG_MessageTrack* r = reinterpret_cast<SG_MessageTrack*>(recvBuf);


			unsigned char numLaps = (r->lapID * 2) + 1;

			if (r->lapID >= 8)
			{
				extralaps = 1;
			}

			int lapValues[] = { 10, 15, 20, 25, 30, 35, 40, 50, 69, 80, 90, 127 };

			if (r->lapID >= 4 && r->lapID <= 15) {
				numLaps = lapValues[r->lapID - 4];
			}



			unsigned char* numLapsV = (unsigned char*)&pBuf[(0x80096b20 + 0x1d33) & 0xffffff];
			*numLapsV = numLaps;

			octr->levelID = r->trackID;


			octr->CurrState = LOBBY_SPECIALPICK;


			break;
		}

		case SG_SPECIAL:
		{
			SG_MessageSpecial* r = reinterpret_cast<SG_MessageSpecial*>(recvBuf);

			// Copy all gamemode toggles
			memcpy(octr->gamemodes, r->gamemodes, sizeof(r->gamemodes));
			
			// Ensure NORMAL is always enabled
			octr->gamemodes[NORMAL] = true;

			// Set prev_special for backward compatibility
			prev_special = 0;
			for (int i = 0; i < 18; i++) {
				if (octr->gamemodes[i]) {
					prev_special |= (1 << i);
				}
			}
			
			// Apply specific cheat effects based on enabled modes
			// Default, disable cheats
			int* cheats = (int*)&pBuf[0x80096b28 & 0xffffff];
			*cheats &= ~(0x100000 | 0x80000 | 0x400 | 0x80000 | 0x400000 | 0x8000000 | 0x10000);


			//turbo counter cheat not needed on client side, can be enabled on the launcher
			
			// Apply ICY_TRACKS cheat if enabled
			if (octr->gamemodes[ICY_TRACKS]) {
				*(int*)&pBuf[(0x80096b28) & 0xffffff] |= 0x80000;
				printf("\033[1;34m\n MODE: ❄️ ICY TRACKS ❄️ \n\033[0m");
			}
			
			// Apply RETRO_FUELED cheat if enabled
			if (octr->gamemodes[RETRO_FUELED]) {
				*(int*)&pBuf[(0x80096b28) & 0xffffff] |= 0x100000;
				printf("\033[1;38;5;214m\n MODE: 🔥 RETRO FUELED 🔥 \n\033[0m");
			}

            // Print all enabled modes
            for (int i = 0; i < 18; i++) {
                if (octr->gamemodes[i] && i != ICY_TRACKS && i != RETRO_FUELED) {
                    printf("\n MODE: %s ENABLED\n", special_name[i]);
                }
            }

			octr->CurrState = LOBBY_CHARACTER_PICK;
			break;
		}
		case SG_CHARACTER:
		{

			SG_MessageCharacter* r = reinterpret_cast<SG_MessageCharacter*>(recvBuf);

			unsigned char clientID = r->clientID;
			unsigned char characterID = r->characterID;
			//unsigned char ogEngine = r-> characterID;
			if (clientID == octr->DriverID) break;
			if (clientID < octr->DriverID) slot = clientID + 1;
			if (clientID > octr->DriverID) slot = clientID;

			short* characterIDV = (short*)&pBuf[(0x80086e84 + (2 * slot)) & 0xffffff];
			*characterIDV = characterID;

			//this defines the default engine if enginetype is > 4 (max), but only for other players, if driver->driverID != 0

			//int desiredengines[] = { 0, 0, 2, 1, 1, 2, 3, 3,
			//		  1, 2, 3, 0, 2, 3, 0, 0 };

			//ogEngine = desiredengines[r->characterID];
			//octr->OGengine[slot] = ogEngine;


			octr->boolLockedInCharacters[clientID] = r->boolLockedIn;


			
			break;
		}
		case SG_ENGINE:
		{
			SG_MessageEngine* r = reinterpret_cast<SG_MessageEngine*>(recvBuf);

			unsigned char clientID = r->clientID;
			unsigned char engineID = r->enginetype;


			if (clientID == octr->DriverID) break;
			if (clientID < octr->DriverID) slot = clientID + 1;
			if (clientID > octr->DriverID) slot = clientID;
			
			//it works i love onlinectr

			octr->enginetype[slot] = (engineID > 3) ? 3 : engineID;

			octr->boolLockedInEnginee[clientID] = r->boolLockedIn;


			
			break;
		}

		case SG_STARTLOADING:
		{
			// variable reuse, wait a few frames,
			// so screen updates with green names
			octr->CountPressX = 0;
			octr->CurrState = LOBBY_START_LOADING;

			break;
		}

		case SG_STARTRACE:
		{
			octr->CurrState = GAME_START_RACE;

			break;
		}

		case SG_RACEDATA:
		{

			if (octr->CurrState < GAME_WAIT_FOR_RACE)
				break;

			int sdata_Loading_stage =
				*(int*)&pBuf[0x8008d0f8 & 0xffffff];

			if (sdata_Loading_stage != -1)
				break;

			SG_EverythingKart* r = reinterpret_cast<SG_EverythingKart*>(recvBuf);

			int clientID = r->clientID;
			if (clientID == octr->DriverID) break;
			if (clientID < octr->DriverID) slot = clientID + 1;
			if (clientID > octr->DriverID) slot = clientID;

			//ps1ptr<Gamepad> gamepad = pBuf.at<Gamepad>(0x80096804 + (slot * 0x50), false); //do not prefetch so we can fetch concurrently
			//ps1ptr<int> psxPtr = pBuf.at<int>(0x8009900c + (slot * 4), false); //do not prefetch so we can fetch concurrently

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

			Gamepad* gamepad = (Gamepad*)&pBuf[(0x80096804 + (slot * 0x50)) & 0xffffff];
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

			int psxPtr = *(int*)&pBuf[(0x8009900c + (slot * 4)) & 0xffffff];
			psxPtr &= 0xffffff;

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
			SG_MessageWeapon* r = reinterpret_cast<SG_MessageWeapon*>(recvBuf);

			int clientID = r->clientID;
			if (clientID == octr->DriverID) break;
			if (clientID < octr->DriverID) slot = clientID + 1;
			if (clientID > octr->DriverID) slot = clientID;

			octr->Shoot[slot].boolNow = 1;
			octr->Shoot[slot].Weapon = r->weapon;
			octr->Shoot[slot].boolJuiced = r->juiced;
			octr->Shoot[slot].flags = r->flags;
			
			

			break;
		}

		case SG_WARPCLOCK:
		{
			SG_MessageWarpclock* r = reinterpret_cast<SG_MessageWarpclock*>(recvBuf);

			//at least it works xd
			prev_warpclock = r->warpclock;

			if (octr->warpclock != prev_warpclock) {
				octr->warpclock = r->warpclock;
			}
			

			break;
		}
		case SG_FINISHTIMER:
		{
			SG_MessageFinishTimer* r = reinterpret_cast<SG_MessageFinishTimer*>(recvBuf);
			if (r->finishracetimer != prev_finishtimer) {
				octr->finishracetimer = r->finishracetimer;
				prev_finishtimer = octr->finishracetimer;
			}
			

			break;
		}
		case SG_ENDRACE:
		{

			SG_MessageEndRace* r = reinterpret_cast<SG_MessageEndRace*>(recvBuf);

			int clientID = r->clientID;
			if (clientID == octr->DriverID) break;
			if (clientID < octr->DriverID) slot = clientID + 1;
			if (clientID > octr->DriverID) slot = clientID;

			
			if (squaredelay[slot] == 0) {
				squaredelay[slot] = clock();
			}

				if (((clock() - squaredelay[slot]) / CLOCKS_PER_SEC) >= 3) {

					// make this player hold SQUARE
					Gamepad* gamepad = (Gamepad*)&pBuf[(0x80096804 + (slot * 0x50)) & 0xffffff];
					gamepad->buttonsHeldCurrFrame = 0x20;
					gamepad->buttonsTapped = 0;
					gamepad->buttonsReleased = 0;
					gamepad->buttonsHeldPrevFrame = 0x20;
					
					
			}

		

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
	char response = 0;

	if (clientHost == 0)
		return;

	while (enet_host_service(clientHost, &event, 0) > 0)
	{
		switch (event.type)
		{
		case ENET_EVENT_TYPE_RECEIVE:
		{
			ProcessReceiveEvent(event.packet);
			break;
		}

		case ENET_EVENT_TYPE_DISCONNECT:
		{
			// Si serverPeer ya es 0, el disconnect fue intencional
			// (SG_PASSWORD_REJECTED o SG_ROOMTYPE_REJECTED ya lo manejaron)
			if (serverPeer == 0)
				break;

			system("cls");
			PrintBanner(SHOW_NAME);
			printf("\nClient: Connection Dropped (Server Full or Server Offline)...  ");
			passwordSent = false;
			serverPeer = 0;
			octr->CurrState = -1;
			break;
		}

		default:
			break;
		}

		enet_packet_destroy(event.packet);
	}
}

void PrintBanner(char show_name)
{
	printf("\033[0;32m");


	printf("   ____    _    ____  __  __  _____  _____    _    _   _ \n");
	printf("  / ___|  / \\  / ___||  \\/  |/ _ \\ \\/ /_ _|  / \\  | \\ | |\n");
	printf(" | |  _  / _ \\ \\___ \\| |\\/| | | | \\  / | |  / _ \\ |  \\| |\n");
	printf(" | |_| |/ ___ \\ ___) | |  | | |_| /  \\ | | / ___ \\| |\\  |\n");
	printf("  \\____/_/   \\_\\____/|_|  |_|\\___/_/\\_\\___/_/   \\_\\_| \\_|\n");
	printf("                                                          \n");


	printf("\033[0m");

	printf(" Gasmoxian Client (press CTRL + C to quit)\n Build %s (%s)\n\n", __DATE__, __TIME__);

	if (show_name == true) printf(" Welcome to OnlineCTR Gasmoxian: %s!\n", (const char*)name);
}

void StartAnimation()
{
	char spinner_chars[] = "|/-\\";
	static int spinner_length = sizeof(spinner_chars) - 1; // exclude the NULL terminator
	static int delay = 0;
	static int i = 0;

	printf("\b%c", spinner_chars[i]); // '\b' moves the cursor back one position
	fflush(stdout); // ensure the output is printed immediately

	i = (i + 1) % spinner_length;
}

void StopAnimation()
{
	printf("\b \b\n"); // clear the spinner character when done
	fflush(stdout); // ensure the output is printed immediately
}

void DisconSELECT()
{
	int hold = *(int*)&pBuf[(0x80096804 + 0x10) & 0xffffff];

	if ((hold & 0x2000) != 0)
	{
		// Sleep() triggers server timeout
		// just in case client isnt disconnected
		StopAnimation();
		printf("Client: Disconnected (ID: DSELECT)...  ");
		enet_peer_disconnect_now(serverPeer, 0);
		serverPeer = 0;

		// to go the lobby browser
		octr->autoRetryJoinRoomIndex = -1;
		octr->CurrState = -1;
		lockengineandcharacter = false;

		octr->roomType = 0;
		octr->rTypelocked = 0;

		return;
	}
}

void DisconAFK()
{
	StopAnimation();
	printf("Client: Kicked, reason: AFK  ");
	enet_peer_disconnect_now(serverPeer, 0);
	serverPeer = 0;

	// to go the lobby browser
	octr->CurrState = -1;
	lockengineandcharacter = false;
	octr->roomType = 0;
	octr->rTypelocked = 0;
	return;
}
void ClearInputBuffer()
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

	StopAnimation();
	printf("Client: Waiting to connect to a server...  ");
	octr->CurrState = LAUNCH_PICK_SERVER;
}

void printUntilPeriod(const char* str)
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
int StaticRoomID = 0;
void StatePC_Launch_PickServer()
{
	ENetAddress addr;
	static char dns_string[32] = { 0 };
	static char localServer;

	// local server
	char ip[100];
	char portStr[PORT_SIZE];
	int port;

	// quit if disconnected, but not loaded
	// back into the selection screen yet
	int gGT_levelID = *(int*)&pBuf[(0x80096b20 + 0x1a10) & 0xffffff];

	// must be in cutscene level to see country selector
	if (gGT_levelID!= LOBBY_LEVEL_ID)
		return;

	// quit if in loading screen (force-reconnect)
	int sdata_Loading_stage = *(int*)&pBuf[0x8008d0f8 & 0xffffff];

	if (sdata_Loading_stage != -1)
		return;

		if (serverPeer != 0)
		{
			//when it dc's it ends up here. Either this is causing the enet dc or the client is bugged to call this function again when it shouldn't
			printf("Disconnecting from old server...\n");
			enet_peer_disconnect_now(serverPeer, 0);
			serverPeer = 0;
		}
	

	// return now if the server selection hasn't been selected yet
	if (octr->serverLockIn1 == 0)
		return;

	// === Now Selecting Country ===
	//instead of octr, maybe do a separate variable.
	octr->boolClientBusy = 1; //this probably needs to be atomic to avoid race conditions, but I don't know if that's possible
	StaticServerID = octr->serverCountry;

	switch (octr->serverCountry)
	{
		// MEDNAFEN PERU
		case 0:
		{
			strcpy_s(dns_string, sizeof(dns_string), "mednafen-peru2.ddns.net"); 
			enet_address_set_host(&addr, dns_string);
			addr.port = 54321; 

			break;
		}
		// MEDNAFEN USA)
		case 1:
		{
			strcpy_s(dns_string, sizeof(dns_string), "mednafen-us.ddns.net"); 
			enet_address_set_host(&addr, dns_string);
			addr.port = 54321;

			break;
		}
		//GASMOX CHILE
		case 2:
		{
			strcpy_s(dns_string, sizeof(dns_string), "ctr.ryu7w7.xyz");
			enet_address_set_host(&addr, dns_string);
			addr.port = 5727;
			break;
		}
		//GASMOX BRASIL
		case 3:
		{
			strcpy_s(dns_string, sizeof(dns_string), "gasmoxbr.duckdns.org");
			enet_address_set_host(&addr, dns_string);
			addr.port = 5029;
			break;
		}
		//GASMOX ASIA
		case 4:
		{
			strcpy_s(dns_string, sizeof(dns_string), "38.47.191.253");
			enet_address_set_host(&addr, dns_string);
			addr.port = 7777;
			break;
		}

		// PRIVATE SERVER
		case 5:
		{
			StopAnimation();

			// IP and Port should be inside the .txt
			//IP is the first line in the txt
			//PORT is the 2nd line
			const char* filePath = ".\\data\\host\\host.txt";
			FILE* file;
			errno_t err = fopen_s(&file, filePath, "r");


			if (err != 0)
			{
				printf("\nError: Could not open private server file /data/host/host.txt %s\n", filePath);


			private_server_ip:
				ClearInputBuffer(); 
				printf("\nEnter manually server IP Address: ");

				if (fgets(ip, sizeof(ip), stdin) == NULL)
				{
					printf("\nError: Invalid IP address!\n");
					goto private_server_ip; 
				}

				
				ip[strcspn(ip, "\n")] = '\0';

		
				if (strlen(ip) == 0) strcpy_s(ip, IP_ADDRESS_SIZE, DEFAULT_IP);

			private_server_port:

				printf("Server Port (0-65535): ");

				if (fgets(portStr, sizeof(portStr), stdin) == NULL)
				{
					printf("\nError: Invalid port input!\n");
					goto private_server_port; 
				}


				portStr[strcspn(portStr, "\n")] = '\0';


				if (strlen(portStr) == 0)
				{
					printf("\nError: The port value cannot be empty!\n");
					goto private_server_port; 
				}


				port = atoi(portStr);


				if (port < 0 || port > 65535)
				{
					printf("\nError: Port value out of range!\n");
					goto private_server_port; 
				}


				enet_address_set_host(&addr, ip);
				addr.port = port;

				localServer = true;

				break;
			}


			if (fgets(ip, sizeof(ip), file) == NULL)
			{
				printf("\nError: Could not read IP from host.txt!\n");
				fclose(file);
				break;
			}

			ip[strcspn(ip, "\n")] = '\0'; 


			if (fgets(portStr, sizeof(portStr), file) == NULL)
			{
				printf("\nError: Could not read port from host.txt!\n");
				fclose(file);
				break;
			}

			portStr[strcspn(portStr, "\n")] = '\0'; 


			port = atoi(portStr);


			if (port < 0 || port > 65535)
			{
				printf("\nError: Port value out of range, try a smaller number!\n");
				fclose(file);
				break;
			}


			fclose(file);


