⚠️🚨 This is entirely vibe code slop, but it was useful so I wanted to share 🥀 🚨⚠️
# Framework Desktop SSD Fan (Linux)

Raise the fan by SSD temperature on the Framework Desktop.

The firmware's fan curve follows the processor only, so the fan can stay off while the SSD is hot.

| When | Fan |
|------|-----|
| SSD at 53 C | 45% |
| SSD at 58 C | 70% |
| SSD at 65 C | 100% |
| Processor at 75 C while the script has the fan | 100% |
| SSD under 50 C for a minute, or service stopped | Back to the firmware |

Measured on one machine, same heavy SSD read load: 80 C and throttling without it, 60-65 C for 15 minutes with it.

## Prerequisites

- Framework Desktop (Ryzen AI Max)
- `framework_tool` (Framework's command line tool) at `/usr/bin/framework_tool`
- sudo rights

## Setup

```bash
sudo install -m 755 ssd-fan /usr/local/sbin/ssd-fan
sudo install -m 644 ssd-fan.service /etc/systemd/system/ssd-fan.service
sudo systemctl daemon-reload
sudo systemctl enable --now ssd-fan
```

## Verify

```bash
systemctl status ssd-fan
journalctl -u ssd-fan -f   # one line per fan change
```

## Troubleshooting

**Fan jumps between 45% and 100%:**
Known. The processor is around 75 C and that threshold has no slack.

**Undo everything:**

```bash
sudo systemctl disable --now ssd-fan
sudo rm /usr/local/sbin/ssd-fan /etc/systemd/system/ssd-fan.service
```
