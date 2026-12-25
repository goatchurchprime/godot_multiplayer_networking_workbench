# Godot4 Multiplayer networking workbench

This utility wraps the workings of the three [highlevel multiplayer](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html)
networking protocols (**ENet**, **Websockets**, and **WebRTC**) into a plugin that can be dropped into any Godot project to enable it to be networked.

The plugin is optimized for use for Virtual Reality (VR/XR) players and their avatars, but it can be a starting point for any multiplayer application.  Multiplayer game design is a very wide field, and this plugin is for exploring game mechanics and technical requirements as quickly as possible so as to inform early game design-- _and how you are going to avoid depending on realtime interactive physics if you know what is good for you!_

### Lightning talk at GodotCon2024
[![image](https://github.com/user-attachments/assets/b8a64026-3cf3-42bd-a080-d45eeeefba05)](https://www.youtube.com/watch?v=iyRvLdhATFo)

**WebRTC** enables peer to peer networking across the internet without a server.
The signalling (the exchange of a small amount of network routing data between the peers) 
is done using a light-weight MQTT server, of which public versions are available.

![image](https://github.com/user-attachments/assets/ce09a0c1-3b8e-43f7-b58e-cdb54f3733fb)

## Installation

The reusable component is in `addons/player-networking`  
The system logic is embedded in a control panel that you can make invisible and operate externally with a 
restricted set of options tuned to your application, but it is exposed for the purpose of 
experimentation and debugging.

### Addons

The runtime dependencies are declared in `addons.jsonc` and installed with
[GodotEnv](https://github.com/chickensoft-games/GodotEnv). The repository pins
the GodotEnv tool version as well as each addon source. From a fresh clone:

```sh
nix shell nixpkgs#dotnet-sdk_8 nixpkgs#unzip
dotnet tool restore
dotnet tool run godotenv addons install
```

This installs MQTT `V1.5`, TwoVoIP `v7.0.2`, and the official
`godotengine/webrtc-native` `1.2.2-stable` extension archive recorded in the
manifest.

The generated addon directories and `.addons` download cache are ignored by
Git. Do not edit installed dependencies here; make and test changes in their
own repositories, publish a release or commit, and then update `addons.jsonc`.

The optional Vizeme/ONNX addons are not installed because the current
workbench does not use them. `docs/VISEME_INTEGRATION.md` records the intended
future boundary without making those libraries runtime dependencies.

TwoVoIP 7.0.2 deliberately leaves its new echo cancellation, denoising and AGC
controls for the demo UI to bind explicitly. Until that small integration is
complete, `addons/player-networking/RecordingFeature.gd` retains the old
`init_voip_mic()` and `set_opus_values()` calls as visible work to be reviewed;
there is no compatibility shim.

* [WebRTC plugin - Godot 4.1+](https://godotengine.org/asset-library/asset/2103)
  is required for the WebRTC protocol and is comparatively large because it
  includes native libraries for all supported platforms.

* **addons/player-networking** is the addon that this project is a demo for.  It is not yet ready to be 
released as an addon it its own right.
 

## Operation

The **NetworkGateway** scene runs the entire process and is composed of a tree of UI Control nodes 
that can be used directly to visualize the state for debugging, or hidden behind another conventional multiplayer UI
such as a lobby (or "plaza", a term used to refer to players who can see one another on the MQTT server 
but have not partied-up into their chosen groups).

The main script **NetworkGateway.gd** manages the choice of protocol and the connections, while 
**PlayerConnections.gd** manages the players spawning and removal.

### Demo project

The toy example in this repo lets you show and hide the NetworkGateway panel, and \[Connect\] to the 
default WebRTC gateway.  This lets you talk to other players and see them move around their cursor.
![image](https://github.com/user-attachments/assets/190e8908-c553-4a67-bdcf-e296a033a6aa)

The lettered cards (make more with \[New Card\]) are synchronized by the `MultiplayerSpawner` and `MultiplayerSynchronizer`
nodes.  As you can see, they are out of sync with the players, whose motion follows the pose playback clock.

Signalling is all done through the the public broker connected to [test.mosquitto.org](http://test.mosquitto.org/) and you can sniff out all the signals if you run the command:

> mosquitto_sub -h mosquitto.doesliverpool.xyz -t "cabbage/#" -v

This dumps everything in the room `cabbage` to the command line.  You can choose other rooms, so that connection 
can be like meet.jit.si.  

If you don't have WebRTC, you can connect using \[CS\] for Create ENET Server and \[CC\] for Connect as ENET client 
and it should all work on a local area network using UDP packet discovery.

## The plaza area

The on-boarding, match-making, authentication and lobby systems provided by many third-party multiplayer management services 
is usually very specialized and complex.  This plugin is designed to get to the point without any unnecessary hassle, accounts 
or external servers.  

Any number of players can connect to a given room/topic on an MQTT server provided they each pick a random `client_id`.  
The initial state us `unconnected` to any Game server (though connected to the MQTT server in a way that lets them see 
where all the players in that room are in relation to other game servers.  You can enter this state by selecting 
`As necessary manual`.  

The MQTT interface gives an easy platform on which to exchange text messages and identity tokens you can use to .
verify who your friends are should it be necessary.

![image](https://github.com/user-attachments/assets/cd83f90f-643f-4755-944e-0e64723ece3f)

Any player in a room can assign themselves `As server` in a room.  They are then deemed to have connected to themself as a Game server.  
Any other player can select a player who is a Game server and assign themselves `As client` to that server.
The option `As necessary` is to automate the process of checking if there is a player who is a Game server in a room, and assigning 
themselve as a client, or upgrading themselves to a Game server if no suitable one exists.

Once a Game server player has accepted another player as a client, the WebRTC connection between them is established through 
which VoIP and [High Level Multiplayer operations](https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html) 
can proceed.  This Multiplayer Workbench addon manages the player connections and on-boarding to provide you with 
an even higher level multiplayer interface that can be dropped into any game with a minimum of hassle.


### Players

The first child of the configured players node is the local player. Each peer
instantiates the same player scene and adds a child named `PlayerFrame` with
either `PlayerFrameLocal.gd` or `PlayerFrameRemote.gd`. The player scene owns
its pose. A pointer needs just three motion methods.

```gdscript
func PF_capturepose() -> Vector2:
    return position

func PF_interpolatepose(a: Vector2, b: Vector2, t: float) -> Vector2:
    return a.lerp(b, t)

func PF_applypose(pose: Vector2) -> void:
    position = pose
```

Return a fresh, complete snapshot and treat queued values as immutable.
The [workbench player](controlplayer.gd) uses a dictionary. It interpolates
position and microphone level linearly, and steps visibility at the next sample.
The optional `PF_doppelgangerpose(pose, initial_pose)` returns a transformed
copy of a decoded pose. The first snapshot stays available for fixed placement.

The sender defaults to 30 Hz and sends `{timestamp, sequence, data}` on the
reliable `RPC_networkedavatarpose` channel. The timestamp is in sender seconds.
Sequence numbers count captures including private snapshots, so gaps are normal.
Each receiver keeps up to 384 complete poses ordered by timestamp. Playback
uses the TwoVoIP peer offset when available, otherwise the minimum observed
arrival offset, and the existing lag slider (200 ms by default). It holds an
endpoint when a neighbour is missing, ignores duplicates and played history,
and discards old poses as playback advances.

#### Manual pose measurements

Open the network panel and drag **Local pose rate** between 5 and 60 Hz.
The slider changes the sender for all peers and the live doppelganger. It
leaves voice and the playback delay alone. There is no automatic rate control.

Enable the doppelganger and select it under **Players** to compare motion
at different rates without a second machine. Start with zero simulated loss
and jitter, then change one variable at a time. The doppelganger passes
through the same codec and interpolation as a remote player.

- **Local** measures samples per second, average serialised bytes per pose and
  payload kbit/s for one stream over roughly one second. It includes samples
  generated for recording or the doppelganger. With no active stream it reads zero.
- **TX** estimates total outgoing pose payload across network recipients.
  It excludes the doppelganger, recording, audio, setup, probes, protocol
  overhead and retransmissions.
- **RX** counts accepted poses from the selected player per second.
  **Headroom** is the latest pose time minus the playback time. A negative
  value means the player is holding the last pose.
- **RTT** measures an unreliable application echo every second while the panel
  is visible and a network peer is selected. It includes frame scheduling.
  Update both peers for the new RPC. **RTC queue** sums outgoing buffered bytes
  across the selected direct WebRTC peer's data channels. An empty queue
  does not establish available bandwidth. A dash means unavailable.

#### Optional codec pair

Without a codec, `data` is the pose itself. Use values Godot can serialise
without objects. Both example scenes use this uncompressed path.

- `PF_encodepose(pose, force_keyframe := false)` returns a serialisable payload.
  A true flag requires a self-contained packet. Joining peers and recordings
  get one in `snapshotpose`. The next broadcast also seeds all receivers.
- `PF_decodepose(packet)` returns a complete pose or null to skip an undecodable
  sample. The argument is the payload alone. Keep any baseline identifiers in
  that payload and codec state on each player instance. The simulated link
  can drop or reorder packets before decoding. A remote recording uses the
  receiving player's encoder to write independent frames.

#### Lifecycle and configuration

- `PF_initlocalplayer()` initialises the local player.
- `PF_spawninfo_fornewplayer()` supplies spawn data on the server.
  `PF_spawninfo_receivedfromserver(sfd, PlayerConnection)` applies it on the
  client and calls `PlayerConnection.spawninfoforclientprocessed()`.
- `PF_processlocalavatarposition(delta)` updates local input every render frame.
- `PF_getavatarconfiguration(only_if_updated)` returns persistent properties.
  With true, consume a pending change or return null. With false, return a
  full snapshot without clearing pending changes.
- `PF_applyavatarconfiguration(configuration)` applies the persistent snapshot
  at startup and when a newer revision arrives.

A reliable setup includes the scene path, configuration, revision and initial
pose packet. A name change preserves the active queue. Changing the scene via
`PlayerConnections.replace_local_avatar(scene_path)` starts a new queue.
The replacement must publish its configuration before motion resumes.
`PlayerFrameLocal.resendavatarsetup()` forces a fresh setup.

The players container may implement `resolve_remote_avatar_scene(path: String) -> String`.
It returns the local scene path for an incoming avatar before creation or
replacement. Without it the advertised path is used unchanged. The selected
scene must understand the incoming setup and pose format. Resolution is local
and synchronous, and leaves the sender's dictionary intact.

After a scene becomes available, call `PlayerConnections.retry_remote_avatar_scene(path)`
with the original advertised path. Only matching live fallback players are
reconsidered. The workbench keeps one setup and the newest accepted raw pose
for each fallback. The native scene must be able to decode that packet by
itself. The existing replacement path rebinds voice and preserves authority.
Changing the advertised scene or disconnecting cancels the pending retry.
No download service or extra network message is required by the workbench.


**Migration.** Upgrade both peers together. Remove the replication
`PlayerAnimation` and implement the three pose methods. Replace track-indexed
spawn fields with player-defined data. The demo uses `position`. Old peers and
track recordings require the previous workbench revision `a415d51`.

#### Testing

Run the acceptance scripts with a fresh user data directory. The replay test
creates `user://logrec.dat` and refuses to overwrite an existing recording.

```sh
for test in tests/*acceptance.gd; do
    XDG_DATA_HOME=$(mktemp -d) godot4 --headless --audio-driver Dummy --script "$test"
done
```

For the loopback test, start the host and then the joining instance in separate
terminals using the same unused UDP port.

```sh
godot4 --headless --audio-driver Dummy --script tests/pose_join.gd -- host 39164
godot4 --headless --audio-driver Dummy --script tests/pose_join.gd -- join 39164
```

### Audio

The audio chunks are 20ms long and are compressed to about 30bytes each to give roughly a 1.5kB/second audio data channel.
It's either operated by PTT (Push-to-talk) or VoX (Voice operated switch), so it's not intended to be a continuous stream.

The Remote Player needs a node called `AudioStreamPlayer` that the `PlayerFrameRemote` object pushes its audio packets to.  
This can be type `AudioStreamPlayer3D` or `AudioStreamPlayer2D` (even though these don't inheret from the same type).

## License

The Multiplayer Networking Workbench's own source is available under the
[MIT License](LICENSE). Dependencies retain their respective licenses and are
not relicensed by this project.
