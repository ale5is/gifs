#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <enet/enet.h>

int main(int argc, char** argv)
{
	const char* hostName = argc > 1 ? argv[1] : "127.0.0.1";
	unsigned int port = argc > 2 ? (unsigned int)atoi(argv[2]) : 64001;
	ENetAddress address;
	ENetHost* client;
	ENetPeer* peer;
	ENetEvent event;
	int connected = 0;
	int receivedRooms = 0;
	int jsonOutput = 0;
	int latencyMs = -1;
	unsigned char roomStates[16] = { 0 };
	enet_uint32 connectedAt = 0;
	int attempt;
	int i;
	for (i = 1; i < argc; i++)
		if (strcmp(argv[i], "--json") == 0)
			jsonOutput = 1;

	if (enet_initialize() != 0)
	{
		fprintf(stderr, "ENet initialization failed.\n");
		return EXIT_FAILURE;
	}

	client = enet_host_create(NULL, 1, 1, 0, 0);
	if (client == NULL)
	{
		fprintf(stderr, "Could not create ENet probe host.\n");
		enet_deinitialize();
		return EXIT_FAILURE;
	}

	if (enet_address_set_host(&address, hostName) != 0)
	{
		fprintf(stderr, "Could not resolve %s.\n", hostName);
		enet_host_destroy(client);
		enet_deinitialize();
		return EXIT_FAILURE;
	}
	address.port = (enet_uint16)port;

	peer = enet_host_connect(client, &address, 1, 0);
	if (peer == NULL)
	{
		fprintf(stderr, "Could not create ENet peer.\n");
		enet_host_destroy(client);
		enet_deinitialize();
		return EXIT_FAILURE;
	}

	for (attempt = 0; attempt < 40 && !receivedRooms; attempt++)
	{
		while (enet_host_service(client, &event, 250) > 0)
		{
			if (event.type == ENET_EVENT_TYPE_CONNECT)
			{
				connected = 1;
					connectedAt = enet_time_get();
			}
			else if (event.type == ENET_EVENT_TYPE_RECEIVE)
			{
				const enet_uint8* data = event.packet->data;
				size_t length = event.packet->dataLength;
				if (length == 12 && (data[0] & 0x0f) == 0 &&
					data[1] == 16 && data[2] == 3 && data[3] == 0)
				{
					receivedRooms = 1;
						latencyMs = (int)(enet_time_get() - connectedAt);
						for (i = 0; i < 16; i++)
						{
							unsigned char packed = data[4 + (i / 2)];
							roomStates[i] = (i & 1) ? (packed >> 4) : (packed & 0x0f);
						}
				}
				enet_packet_destroy(event.packet);
			}
			else if (event.type == ENET_EVENT_TYPE_DISCONNECT)
			{
				fprintf(stderr, "Server disconnected the probe.\n");
				attempt = 40;
				break;
			}
		}
	}

	if (connected)
		enet_peer_disconnect_now(peer, 0);
	else
		enet_peer_reset(peer);

	enet_host_destroy(client);
	enet_deinitialize();

	if (!receivedRooms)
	{
		fprintf(stderr, "GServer did not return a valid SG_ROOMS packet.\n");
		return EXIT_FAILURE;
	}

	if (jsonOutput)
	{
		printf("{\"online\":true,\"protocolVersion\":3,\"rooms\":16,\"latencyMs\":%d,\"roomStates\":[", latencyMs);
		for (i = 0; i < 16; i++)
			printf("%s%u", i ? "," : "", (unsigned int)roomStates[i]);
		printf("]}\n");
	}
	else
	{
		printf("Connected to GServer at %s:%u.\n", hostName, port);
		printf("Received SG_ROOMS: protocol v3, 16 rooms.\n");
	}

	return EXIT_SUCCESS;
}
