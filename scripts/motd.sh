#!/bin/bash
clear
printf '\n'
printf '  \033[1;36mCloud desktop\033[0m  \033[2m— running inside the Freebuff sandbox\033[0m\n\n'
printf '  This is a real X11 desktop in this VM, streamed to your browser.\n'
printf '  It is a live shell: type in it, run commands, see them render.\n\n'
printf '  host   %s\n' "$(uname -n)"
printf '  kernel %s\n' "$(uname -sr)"
printf '  cpus   %s\n' "$(nproc)"
printf '  memory %s MB\n' "$(awk '/MemTotal/{printf "%d", $2/1024}' /proc/meminfo)"
printf '  date   %s\n\n' "$(date -u '+%Y-%m-%d %H:%M UTC')"
printf '  \033[2mtip: click the screen first so the keyboard has focus.\033[0m\n\n'
exec bash --noprofile --norc -i
