# CTBRec server Docker image based on Alpine + s6-overlay

CTBRec is a streaming media recorder. This image runs the CTBRec server under s6-overlay with persistent configuration and recording directories.

## Contents

- [Quick start](#quick-start)
- [Docker Compose](#docker-compose)
- [Hardware acceleration](#hardware-acceleration)
- [Configuration](#configuration)
- [Updating the container](#updating-the-container)
- [NAS installations](#nas-installations)
- [Web interface and default configuration](#web-interface-and-default-configuration)
- [Shell access](#shell-access)
- [Ancillary scripts](#ancillary-scripts)

## Quick start

Adjust the paths, ports, timezone and user/group IDs to suit your host.

```sh
docker run -d \
    --name=ctbrec-alpine \
    --restart unless-stopped \
    --stop-timeout 960 \
    -p 18080:8080 \
    -p 18443:8443 \
    -v /where/ever/media:/app/media:rw \
    -v /where/ever/.config/ctbrec:/app/config:rw \
    -e S6_SERVICES_GRACETIME=750000 \
    -e TZ=Australia/Sydney \
    -e PGID=1001 \
    -e PUID=1001 \
    jafea7/ctbrec-alpine:<version>
```

For GPU access, see [Hardware acceleration](#hardware-acceleration).

## Docker Compose

The repository includes a `docker-compose.yml` and `.env` file. Alternatively, use the following example:

```yaml
services:
  ctbrec-alpine:
    image: jafea7/ctbrec-alpine:<version>
    container_name: ctbrec-alpine
    stop_grace_period: 16m
    environment:
      S6_SERVICES_GRACETIME: "750000"
      TZ: Australia/Sydney
      PGID: "1001"
      PUID: "1001"
    ports:
      - "18080:8080"
      - "18443:8443"
    volumes:
      - /where/ever/.config/ctbrec:/app/config:rw
      - /where/ever/media:/app/media:rw
    restart: unless-stopped
```

Start the container:

```sh
docker compose up -d
```

## Hardware acceleration

The AMD64 image includes FFmpeg, libva, libva-utils, the Intel media driver (`iHD`) and Mesa VA-API drivers for AMD GPUs (`radeonsi`). The ARM64 build does not install these VA-API packages. NVIDIA CUDA/NVENC and Intel QSV are not specifically configured by this image.

The host must have a working GPU kernel driver and expose a DRM render device. Check the available devices:

```sh
ls -l /dev/dri/
ls -l /dev/dri/by-path/
```

On systems with multiple GPUs, identify the correct render node rather than assuming `renderD128` is always the desired GPU.

### Docker run with hardware acceleration

```sh
docker run -d \
    --name=ctbrec-alpine \
    --restart unless-stopped \
    --stop-timeout 960 \
    --device /dev/dri/renderD128:/dev/dri/renderD128 \
    -p 18080:8080 \
    -p 18443:8443 \
    -v /where/ever/media:/app/media:rw \
    -v /where/ever/.config/ctbrec:/app/config:rw \
    -e S6_SERVICES_GRACETIME=750000 \
    -e TZ=Australia/Sydney \
    -e PGID=1001 \
    -e PUID=1001 \
    jafea7/ctbrec-alpine:<version>
```

### Docker Compose with hardware acceleration

```yaml
services:
  ctbrec-alpine:
    image: jafea7/ctbrec-alpine:<version>
    container_name: ctbrec-alpine
    stop_grace_period: 16m
    devices:
      - /dev/dri/renderD128:/dev/dri/renderD128
    environment:
      S6_SERVICES_GRACETIME: "750000"
      TZ: Australia/Sydney
      PGID: "1001"
      PUID: "1001"
    ports:
      - "18080:8080"
      - "18443:8443"
    volumes:
      - /where/ever/.config/ctbrec:/app/config:rw
      - /where/ever/media:/app/media:rw
    restart: unless-stopped
```

To expose all DRM devices instead, use `--device /dev/dri:/dev/dri` with Docker run, or replace the device mapping in Compose with `/dev/dri:/dev/dri`. Exposing only the required render node is preferable when possible.

### GPU permissions and driver selection

At startup the s6 initialisation service examines `/dev/dri/renderD*`, obtains each device's numeric group ID, reuses or creates a matching container group and adds the `ctbrec` user to it. Manual `group_add`, privileged mode and running CTBRec as root are normally unnecessary. Host security policies must still permit device access.

VA-API driver selection is automatic by default. If necessary, set `LIBVA_DRIVER_NAME=iHD` for supported Intel GPUs or `LIBVA_DRIVER_NAME=radeonsi` for supported AMD GPUs. Do not force a driver unnecessarily, particularly on mixed-GPU systems.

### Verify hardware acceleration

Run the checks as the same user as CTBRec:

```sh
docker exec ctbrec-alpine /command/s6-setuidgid ctbrec id
docker exec ctbrec-alpine /command/s6-setuidgid ctbrec \
    vainfo --display drm --device /dev/dri/renderD128
docker exec ctbrec-alpine ffmpeg -hwaccels
docker exec ctbrec-alpine ffmpeg -encoders
```

An FFmpeg encoder appearing in the list does not guarantee that the GPU supports it. To test H.264 VA-API encoding without using an existing recording:

```sh
docker exec ctbrec-alpine /command/s6-setuidgid ctbrec \
    ffmpeg -hide_banner -vaapi_device /dev/dri/renderD128 \
    -f lavfi -i testsrc2=size=1280x720:rate=30 \
    -vf 'format=nv12,hwupload' -c:v h264_vaapi -t 3 -f null -
```

### Using hardware acceleration in CTBRec

Passing a GPU into the container makes it available to FFmpeg; it does not automatically enable hardware acceleration for every recording or post-processing step.

The default Remux step uses `-c:v copy -c:a copy`, so no video encoding takes place and a GPU is not needed. Keep stream copying when transcoding is unnecessary.

For a VA-API transcode, an illustrative FFmpeg command is:

```sh
ffmpeg -vaapi_device /dev/dri/renderD128 -i input.mkv \
    -vf 'format=nv12,hwupload' -c:v h264_vaapi -b:v 5M \
    -c:a copy output.mkv
```

This is a standalone FFmpeg example, not a drop-in CTBRec argument string. Configure the relevant CTBRec post-processing step according to its FFmpeg argument handling. Codec support depends on the GPU and driver. Hardware decoding, encoding and filtering are separate operations.

## Configuration

### Environment variables

| Variable | Description | Default |
|---|---|---|
| `TZ` | Container timezone | UTC (if not otherwise configured) |
| `PUID` | User ID used by CTBRec | `1000` |
| `PGID` | Group ID used by CTBRec | `1000` |
| `S6_SERVICES_GRACETIME` | Service shutdown grace time in milliseconds | `750000` in examples |
| `LIBVA_DRIVER_NAME` | Optional VA-API driver override | Automatic |

The supplied Compose file uses `CONFIG`, `MEDIA`, `TZ`, `PUID` and `PGID` from `.env`. `CONFIG` and `MEDIA` specify host paths, not CTBRec environment variables.

### Data volumes

| Container path | Permissions | Description |
|---|---|---|
| `/app/config` | Read/write | Persistent configuration and metadata |
| `/app/media` | Read/write | Recordings |

The configured user must have write access to both directories. For NFS exports with root squashing, ensure the host-side ownership and permissions are correct.

### Ports

| Container port | Example host port | Description |
|---|---|---|
| 8080 | 18080 | HTTP |
| 8443 | 18443 | HTTPS |

Publish only the ports you need. If the internal ports are changed in `server.json`, adjust the mappings accordingly.

### Changing container parameters

Stop and recreate the container when changing device mappings, environment variables, ports or volumes. Preserve the existing configuration and media mappings.

## Updating the container

For Docker Compose:

```sh
docker compose pull
docker compose up -d
```

For Docker run:

```sh
docker pull jafea7/ctbrec-alpine:<version>
docker stop ctbrec-alpine
docker rm ctbrec-alpine
```

Then recreate the container using the original Docker run command, including any GPU mappings. Back up the configuration before upgrading. Allow sufficient time for active recordings and post-processing to shut down.

## NAS installations

### QNAP

Specify PUID and PGID in Container Station when creating the container. Prefer an unprivileged user with appropriate access to the mapped directories. GPU access depends on the host driver and Container Station's device-mapping capabilities.

### Synology

Use Docker or Container Manager to download the updated image and recreate the container, retaining its settings and persistent volume mappings. The exact UI varies with DSM version.

### unRAID

From the Docker tab, check for updates and apply the available update to the CTBRec container. Preserve any GPU device mappings and persistent paths.

## Web interface and default configuration

With the example port mappings, access the WebUI at:

- `http://your-host-ip:18080`
- `https://your-host-ip:18443` (TLS enabled)

For a fresh installation, the bundled `server.json` specifies:

- Username: `ctbrec`
- Password: `rocks`

Change the default credentials immediately. Existing installations retain their configuration rather than being reset to these defaults.

The bundled configuration enables the WebUI and TLS, uses one recording directory per model, enables deletion of orphaned recording metadata, and disables Showup.tv.

The default post-processing flow contains:

1. Playlist termination check using `/app/plcheck.sh`.
2. Remux to Matroska (`.mkv`) using video and audio stream copying.
3. Rename using `$sanitize(${modelName})_$sanitize(${siteName})_$format(${localDateTime},yyyyMMdd-HHmmss).${fileSuffix}`.
4. Create a 10 × 9 contact sheet, 4096 pixels wide, with timestamps.

Preview video generation and Apprise notifications are included in the default flow but disabled. Configure your own Apprise endpoint and credentials before enabling notifications.

For existing installations, review custom post-processing flows and remove references to helper scripts that are no longer bundled. Existing configuration is not automatically rewritten by the image initialisation service.

## Shell access

```sh
docker exec -it ctbrec-alpine sh
```

The image uses Alpine's Ash shell rather than Bash.

## Ancillary scripts

The following helpers remain in the repository. Configure optional helpers only where needed.

### plcheck.sh

Checks the termination of `playlist.m3u8` for segmented recordings and appends `#EXT-X-ENDLIST` if required. This is part of the default post-processing flow and should run before remuxing.

```json
{
  "type": "ctbrec.recorder.postprocessing.Script",
  "enabled": true,
  "config": {
    "script.params": "${absolutePath}",
    "script.executable": "/app/plcheck.sh"
  }
}
```

### append.sh

Appends recordings within a specified time period. Do not use when all recordings are saved to a single shared directory.

| Parameter | Description |
|---|---|
| `${absoluteParentPath}` | Directory containing the recordings |
| `time` | Time period in minutes, based on file modification time |

```json
{
  "type": "ctbrec.recorder.postprocessing.Script",
  "enabled": true,
  "config": {
    "script.params": "${absoluteParentPath} time",
    "script.executable": "/app/append.sh"
  }
}
```

Replace `time` with the desired number of minutes. The original files are deleted after successful concatenation. Follow with the RemoveKeepFiles post-processing step to reconcile recording records. Do not combine with `mash.sh`.

| Exit code | Meaning |
|---|---|
| 0 | Normal exit or fewer than two files |
| 1 | Invalid parameters |
| 2 | Video dimensions differ |
| 3 | Concatenation failed |

### mash.sh

Creates a password-protected 7-Zip archive with an MP4 extension. The output is an archive, not a playable video. The password is derived from the SHA-256 hash of the original filename, so this should not be considered strong confidentiality protection against someone who knows the filename.

The first parameter is `${absolutePath}`; an optional second parameter requests deletion of the original after encryption. Preserve the original filename and test extraction before enabling deletion. The `extras` directory contains `unmash.sh` and `unmash.ps1` helpers.

### note2txt.sh

Writes model and recording notes to a `.txt` sidecar with the same base filename as the recording.

The script accepts the recording path, model name, site name, model notes and optional recording notes. Arguments containing spaces must be passed as single arguments.

### reclaim.py

Uses the CTBRec API to delete finished, non-pinned recordings when additional disk space is required. Configure as an ExecuteProgram action for the `NO_SPACE_LEFT` event.

| Variable | Description |
|---|---|
| `SRVURL` | WebUI/API URL, e.g. `https://127.0.0.1:8443` |
| `SRVUSR` | API username |
| `SRVPSS` | API password |
| `RECOVER` | Additional free space required, in bytes |

Supply these explicitly using Docker environment variables or Compose. Do not commit real credentials to source control.

**Warning:** This helper deletes recordings. Ensure the requested free space is achievable. Test on disposable data before enabling automatic deletion. The current implementation iterates API results and does not explicitly sort by recording age; it also requires validation of its free-space logging and arithmetic before production use.

Example event handler:

```json
{
  "actions": [
    {
      "configuration": {"file": "/app/reclaim.py"},
      "name": "execute reclaim.py",
      "type": "ctbrec.event.ExecuteProgram"
    }
  ],
  "event": "NO_SPACE_LEFT",
  "id": "5a1beebb-32dd-43cd-9848-b894121374fe",
  "name": "Recover disk space",
  "predicates": [
    {
      "configuration": {},
      "name": "no space left",
      "type": "ctbrec.event.MatchAllPredicate"
    }
  ]
}
```

The API client used by this helper was originally created by Scooter.
