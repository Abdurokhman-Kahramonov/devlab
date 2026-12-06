# Run the app as a systemd service

The team's app, **shop**, is a Java program: `/opt/shop/shop.jar`. Right now someone starts it by
hand with `java -jar` in a terminal, and when that terminal closes or the machine reboots, the shop
is down. Make Linux run it for you.

Java and the jar are already installed, and there is a system user `shop` for the app.

## Your task
Create a systemd service named `shop` (the file `/etc/systemd/system/shop.service`) that:
1. runs `/usr/bin/java -jar /opt/shop/shop.jar`
2. runs as the user `shop`, not as root
3. restarts the app automatically when it crashes
4. starts when the machine boots

Then start it. The shop listens on port **8080**: `curl localhost:8080/actuator/health` should say
`UP` (it needs 10–30 seconds to start).

## Done when
- `shop.service` is enabled (starts at boot) and active (running).
- The app runs as the user `shop`.
- `http://localhost:8080/actuator/health` answers `UP`.
- When the app is killed with `kill -9`, systemd starts it again by itself.

## Commands you'll use
`sudo nano /etc/systemd/system/shop.service`, `sudo systemctl daemon-reload`,
`sudo systemctl enable --now shop`, `systemctl status shop`, `journalctl -u shop`, `curl`.
