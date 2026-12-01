-- put former exec-once commands inside the func and former exec commands outside
hl.on("hyprland.start", function ()

    -- Bar, wallpaper (start persistent StatusNotifierWatcher before qs so reloads/restarts never drop tray icons)
    hl.exec_cmd("bash $HOME/.config/hypr/hyprland/scripts/start_geoclue_agent.sh")
    hl.exec_cmd("bash -c 'systemctl --user start quickshell-sni-watcher.service || true; exec qs -c $qsConfig'")
    hl.exec_cmd("bash $HOME/.config/hypr/custom/scripts/__restore_video_wallpaper.sh")

    -- Core components (authentication, lock screen, notification daemon)
    hl.exec_cmd("gnome-keyring-daemon --start --components=secrets")
    hl.exec_cmd("hypridle")
    hl.exec_cmd("dbus-update-activation-environment --all")
    hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP") -- Some fix idk

    -- Audio
    hl.exec_cmd("easyeffects --hide-window --service-mode")

    -- Input method
    hl.exec_cmd("fcitx5")

    -- Clipboard: history (supervised with per-event timeout & auto-restart to prevent wl-paste pipe deadlocks)
    --hl.exec_cmd("wl-paste --watch cliphist store")
    hl.exec_cmd('bash "$HOME/.config/hypr/hyprland/scripts/cliphist-watch.sh" text')
    hl.exec_cmd('bash "$HOME/.config/hypr/hyprland/scripts/cliphist-watch.sh" image')

    -- Cursor
    hl.exec_cmd("hyprctl setcursor Bibata-Modern-Classic 24")
end)
