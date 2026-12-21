# Minecraft

The server runs on `microwave` from `/opt/letsbuilda/minecraft/`, deployed by the
`minecraft` role. Everything the server writes is in `data/` there. Only root and
`letsbuilda` can read that directory, so run the commands below with `sudo` as your
own user:

```
cd /opt/letsbuilda/minecraft
sudo docker compose ps
sudo docker compose logs -f minecraft
sudo docker compose exec minecraft rcon-cli
```

## Stopping and rebooting

`sudo docker compose stop` asks the server to save and waits up to 60 seconds
(`stop_grace_period`). A container stopped by hand stays stopped, across reboots too,
until `sudo docker compose start`.

Kernel updates install automatically but nothing reboots the host; the weekly deploy
log prints "A reboot is required" when one is pending. Tell players first, then:

```
sudo docker compose stop
sudo reboot
# once it is back
cd /opt/letsbuilda/minecraft && sudo docker compose start
```

## Backups

The `backups` container archives `data/` once a day, uploads it to the private R2
bucket `letsbuilda-minecraft-backups` as `world-<timestamp>.tar.gz`, and deletes
archives older than 7 days. It skips jars, `cache/` and `logs/`; the server downloads
the jars again on start. Each deploy fails if the bucket has no archive from the last
50 hours.

An archive holds the login plugin's password store and `server.properties`, so the
bucket stays private and an archive is never handed to a player. For that, see
[Exporting the world](#exporting-the-world).

The bucket and its key live outside this repository:

- Bucket `letsbuilda-minecraft-backups`, with no public access and no custom domain.
- A lifecycle rule on it that deletes objects after 8 days, in case the container
  stops pruning.
- An R2 API token with Object Read & Write on that bucket only. Its key pair is
  `minecraft_backup_r2_access_key_id` and `minecraft_backup_r2_secret_access_key` in
  the vault.

To see what is in the bucket:

```
sudo docker compose exec backups sh -c 'rclone lsl "r2:$RCLONE_DEST_DIR"'
```

## Restoring a backup

```
cd /opt/letsbuilda/minecraft
sudo docker compose stop
# the scratch directory is mounted at /backups in the container
sudo docker compose run --rm --entrypoint sh backups -c \
  'rclone copy "r2:$RCLONE_DEST_DIR/world-<timestamp>.tar.gz" /backups'
sudo mv data data.old
sudo install -d -o letsbuilda -g letsbuilda -m 0750 data
sudo -u letsbuilda tar -xzf backups/world-<timestamp>.tar.gz -C data
sudo docker compose start
```

Check the world in game, then remove `data.old` and the archive in `backups/`.

## Exporting the world

The `world-export` container archives `data/world` alone once a week, uploads it to
`exports/` in the same bucket and posts a download link to Discord through the
`minecraft_discord_webhook_url` webhook in the vault. The link is signed with the
bucket key and works for 7 days; the bucket stays private. For a fresh export now,
`sudo docker compose restart world-export` and wait 20 minutes.

The same webhook gets a message when either backup fails. Whoever can see that
channel can download the world, so point the webhook at a players-only channel.

To make one by hand instead:

```
cd /opt/letsbuilda/minecraft
sudo docker compose stop minecraft
sudo tar -czf ~/world-$(date +%F).tar.gz -C data world
sudo docker compose start minecraft
```

All three dimensions are inside `data/world`, so the archive opens as a single-player
save as it is. It holds the seed and every player's inventory and position. Leave out
everything else: `plugins/` has password hashes, `logs/` has player IP addresses, and
`server.properties` has the RCON password.
