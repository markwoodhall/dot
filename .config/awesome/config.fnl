(pcall require :luarocks.loader)
(require :awful.autofocus)
(require :awful.hotkeys_popup.keys)

(local gears (require :gears))
(local awful (require :awful))
(local dpi (. (require :beautiful.xresources) :apply_dpi))
(local beautiful (require :beautiful))
(local naughty (require :naughty))
;; usenext serves desktop notifications; naughty lets the name go so it can.
(dbus.release_name :session :org.freedesktop.Notifications)

(fn hostname []
  (let [f (io.popen "/bin/hostname")
        host (or (f:read "*a") "")
        host (string.gsub host "\n$" "")]
    (f:close)
    host))

;; The binary the running usenext was started from, else usenext on the PATH.
(fn usenext-bin []
  (let [f (io.popen "readlink /proc/$(pgrep -xo usenext)/exe 2>/dev/null")
        running (string.gsub (or (f:read "*a") "") "\n$" "")]
    (f:close)
    (if (not= running "") running :usenext)))

;; usenext's window, by its class or title.
(fn usenext-client []
  (accumulate [found nil _ c (ipairs (client.get))]
    (or found
        (and (or (= (string.lower (or c.class "")) :usenext)
                 (= c.name :usenext))
             c))))

;; Sends what's highlighted (or with :--screenshot, a part of the screen) to
;; usenext and goes to it there, as awesome won't switch tags for it; says
;; why when it can't.
(fn usenext-send [extra]
  (let [c client.focus
        bin (usenext-bin)
        argv [bin :send :--from (or (and c c.name) "")]
        _ (when extra (table.insert argv extra))
        started (awful.spawn.easy_async
                  argv
                  (fn [_ stderr _ code]
                    (if (= code 0)
                        (let [u (usenext-client)]
                          (if u
                              (u:jump_to)
                              (naughty.notify {:title "usenext send"
                                               :text "Sent, but there's no usenext window to go to."})))
                        (naughty.notify {:title "usenext send"
                                         :text (if (= stderr "")
                                                   (.. bin " exited " code)
                                                   stderr)}))))]
    ;; A command that can't start gives back why, and never calls back.
    (when (= (type started) :string)
      (naughty.notify {:title "usenext send"
                       :text (.. "Couldn't run " bin ": " started)}))))

;; usenext record, which starts a recording or stops the one going. Once
;; stopped, usenext asks which thread it's for or where to save it, and
;; awesome goes to it; says why when it can't.
(fn usenext-record []
  (let [c client.focus
        bin (usenext-bin)
        started (awful.spawn.easy_async
                  [bin :record :--send :--from (or (and c c.name) "")]
                  (fn [stdout stderr _ code]
                    (if (not= code 0)
                        (naughty.notify {:title "usenext record"
                                         :text (if (= stderr "")
                                                   (.. bin " exited " code)
                                                   stderr)})
                        (stdout:find "sent")
                        (let [u (usenext-client)]
                          (if u
                              (u:jump_to)
                              (naughty.notify {:title "usenext record"
                                               :text "Sent, but there's no usenext window to go to."}))))))]
    ;; A command that can't start gives back why, and never calls back.
    (when (= (type started) :string)
      (naughty.notify {:title "usenext record"
                       :text (.. "Couldn't run " bin ": " started)}))))

;; usenext's launcher, over whatever's focused, so what's launched opens on
;; this tag; says why when it can't.
(fn usenext-launch []
  (let [bin (usenext-bin)
        started (awful.spawn.easy_async
                  [bin :launch]
                  (fn [_ stderr _ code]
                    (when (not= code 0)
                      (naughty.notify {:title "usenext launch"
                                       :text (if (= stderr "")
                                                 (.. bin " exited " code)
                                                 stderr)}))))]
    (when (= (type started) :string)
      (naughty.notify {:title "usenext launch"
                       :text (.. "Couldn't run " bin ": " started)}))))

;; Set up error handling
(when awesome.startup_errors
  (naughty.notify {:preset naughty.config.presets.critical
                   :text awesome.startup_errors
                   :title "Oops, there were errors during startup!"}))

(do
  (var in-error false)
  (awesome.connect_signal "debug::error"
                          (fn [err]
                            (when in-error (lua "return "))
                            (set in-error true)
                            (naughty.notify {:preset naughty.config.presets.critical
                                             :text (tostring err)
                                             :title "Oops, an error happened!"})
                            (set in-error false))))

(beautiful.init (.. (gears.filesystem.get_themes_dir) :default/theme.lua))

;; Set terminal, editor and modkey
(global terminal :kitty)
(global editor (or (os.getenv :EDITOR) :nvim))
(global editor-cmd (.. terminal " -e " editor))
(global modkey :Mod1)

;; Tiling preferences
(set awful.layout.layouts
     [awful.layout.suit.tile.left
      awful.layout.suit.tile
      awful.layout.suit.floating])

;; Wallpaper
(fn set-wallpaper [s]
  (when beautiful.wallpaper
    ;; usenext's theme wallpaper when it has made one, else my own.
    (local themed (.. (os.getenv "HOME") "/.local/state/usenext/wallpaper.png"))
    (var wallpaper (if (gears.filesystem.file_readable themed)
                       themed
                       "/home/markwoodhall/src/mark/dot/wallpaper.png"))
    (when (= (type wallpaper) :function) (set wallpaper (wallpaper s)))
    (gears.wallpaper.maximized wallpaper s true)))

(screen.connect_signal "property::geometry" set-wallpaper)
(awful.screen.connect_for_each_screen (fn [s]
                                        (set-wallpaper s)
                                        (awful.tag [:1 :2 :3 :4 :5 :6 :7 :8 :9]
                                                   s (. awful.layout.layouts 1))))

;; Global key bindings
(global globalkeys
  (gears.table.join 
    (awful.key [modkey] :Escape awful.tag.history.restore
               {:description "go back" :group :tag})
    (awful.key [modkey] :j
               (fn [] (awful.client.focus.byidx 1))
               {:description "focus next by index"
                :group :client})
    (awful.key [modkey] :k
               (fn [] (awful.client.focus.byidx (- 1)))
               {:description "focus previous by index"
                :group :client})
    (awful.key [modkey] :l
               (fn [] (awful.tag.incmwfact 0.05))
               {:description "increase master width factor"
                :group :layout})
    (awful.key [modkey] :h
               (fn [] (awful.tag.incmwfact -0.05))
               {:description "decrease master width factor"
                :group :layout})
    (awful.key [modkey :Shift] :j
               (fn [] (awful.client.swap.byidx 1))
               {:description "swap with next client by index"
                :group :client})
    (awful.key [modkey :Shift] :k
               (fn [] (awful.client.swap.byidx (- 1)))
               {:description "swap with previous client by index"
                :group :client})
    (awful.key [modkey :Shift] :o
               (fn [] (awful.client.movetoscreen))
               {:description "move to screen"
                :group :client})
    (awful.key [modkey] :Return
               (fn [] (awful.spawn terminal))
               {:description "open a terminal"
                :group :launcher})
    (awful.key [modkey :Shift] :r awesome.restart
               {:description "reload awesome"
                :group :awesome})
    (awful.key [modkey :Shift] :e awesome.quit
               {:description "quit awesome"
                :group :awesome})
    (awful.key [modkey] :space
               (fn [] (awful.screen.focus_relative 1))
               {:description "select next"
                :group :layout})
    (awful.key [modkey :Shift] :space
               (fn [] (awful.screen.focus_relative -1))
               {:description "select previous"
                :group :layout})
    (awful.key [modkey] :d
               #(usenext-launch)
               {:description "launch an app with usenext"
                :group :launcher})
    (awful.key [modkey :Shift] :u
               #(usenext-send)
               {:description "send highlighted text to usenext"
                :group :launcher})
    ;; On release: the region picker can't grab the mouse while the key's held.
    (awful.key [modkey :Shift] :s nil
               #(usenext-send :--screenshot)
               {:description "screenshot, to a thread or a folder"
                :group :launcher})
    ;; On release too, and again to stop.
    (awful.key [modkey] :r nil
               #(usenext-record)
               {:description "record the screen, to a thread or Videos"
                :group :launcher})))

;; Application state based keys, e.g. toggle fullscreen, floating, kill
(global clientkeys
  (gears.table.join 
    (awful.key [modkey] :f
               (fn [c]
                 (set c.fullscreen (not c.fullscreen))
                 (c:raise))
               {:description "toggle fullscreen"
                :group :client})
    (awful.key [modkey :Shift] :q (fn [c] (c:kill))
               {:description :close :group :client})
    (awful.key [modkey :Control] :space
               awful.client.floating.toggle
               {:description "toggle floating"
                :group :client})
    (awful.key [modkey] :t
               (fn [c] (set c.ontop (not c.ontop)))
               {:description "toggle keep on top"
                :group :client})))

;; Bind number keys to tags
(for [i 1 9]
  (global globalkeys
    (gears.table.join 
      globalkeys
      (awful.key [modkey] (.. "#" (+ i 9))
                 (fn []
                   (let [screen (awful.screen.focused)
                         tag (. screen.tags i)]
                     (when tag (tag:view_only))))
                 {:description (.. "view tag #" i)
                  :group :tag})
      (awful.key [modkey :Control] (.. "#" (+ i 9))
                 (fn []
                   (let [screen (awful.screen.focused)
                         tag (. screen.tags i)]
                     (when tag (awful.tag.viewtoggle tag))))
                 {:description (.. "toggle tag #" i)
                  :group :tag})
      (awful.key [modkey :Shift] (.. "#" (+ i 9))
                 (fn []
                   (when client.focus
                     (local tag
                       (. client.focus.screen.tags i))
                     (when tag
                       (client.focus:move_to_tag tag))))
                 {:description (.. "move focused client to tag #"
                                   i)
                  :group :tag})
      (awful.key [modkey :Control :Shift]
                 (.. "#" (+ i 9))
                 (fn []
                   (when client.focus
                     (local tag
                       (. client.focus.screen.tags i))
                     (when tag
                       (client.focus:toggle_tag tag))))
                 {:description (.. "toggle focused client on tag #"
                                   i)
                  :group :tag}))))
(root.keys globalkeys)

;; Send programs to certain tags automatically
(set awful.rules.rules
     [{:rule {:class "kitty"}
       :properties {:tag :1}}
      ;; Anchored: rules match classes as Lua patterns, and "usenext" alone
      ;; would send usenext-launcher to tag 1 too.
      {:rule {:class "^usenext$"}
       :properties {:tag :1}}
      {:rule_any {:type ["dialog"]}
       :properties {:floating true}}
      {:rule {:class :Slack}
       :properties {:tag :4 :screen 1}}
      {:rule {:class "google-chrome"}
       :properties {:tag :3 :screen 1}}
      {:rule {:class "org.mozilla.Thunderbird"}
       :properties {:tag :5 :screen 1}}
      {:properties {:border_color "#11111b"
                    :border_width 1
                    :focus awful.client.focus.filter
                    :keys clientkeys
                    :placement (+ awful.placement.no_overlap
                                  awful.placement.no_offscreen)
                    :raise true
                    :screen awful.screen.preferred}
       :rule {}}
      {:properties {:titlebars_enabled false}
       :rule_any {:type [:normal :dialog]}}
      ;; Last, so its placement wins over the default's.
      {:rule {:class "usenext%-launcher"}
       :properties {:floating true
                    :ontop true
                    :skip_taskbar true
                    :placement awful.placement.centered}}])

(client.connect_signal :manage
                       (fn [c]
                         (when (and awesome.startup
                                    (not c.size_hints.user_position)
                                    (not c.size_hints.program_position))
                           (awful.placement.no_offscreen c))))

(client.connect_signal "mouse::enter"
                       (fn [c]
                         (c:emit_signal "request::activate" :mouse_enter
                                        {:raise false})))
(set beautiful.font "System-ui 12")

;; Gaps
(set beautiful.useless_gap 4)

;; Notifications settings
(set naughty.config.defaults.ontop true)
(set naughty.config.defaults.icon_size (dpi 360))
(set naughty.config.defaults.timeout 10)
(set naughty.config.defaults.hover_timeout 300)
(set naughty.config.defaults.title "System Notification Title")
(set naughty.config.defaults.margin (dpi 16))
(set naughty.config.defaults.border_width 0)
(set naughty.config.defaults.width 450)
(set naughty.config.defaults.max_width 450)
(set naughty.config.defaults.max_height 130)
(set naughty.config.defaults.position "top_middle")
(set naughty.config.defaults.font "System-ui 11")
(set naughty.config.defaults.bg "#1e1e2e")
(set naughty.config.defaults.fg "#CDD6f4")

(set naughty.config.padding (dpi 8))
(set naughty.config.spacing (dpi 8))

;; Auto start applications
;; Change caps lock to control
(awful.spawn "setxkbmap -option caps:ctrl_modifier")

(when (= (hostname) "thinking")
  (awful.spawn "xrandr --output eDP-1 --off --output HDMI-1 --off --output DP-1 --off --output DP-3 --off --output DP-2 --primary --mode 2560x1440 --refresh 144 --pos 0x0 --rotate normal --output DP-4 --off"))

(awful.spawn "picom")

(local restart?
      (fn []
        (var restart_detected false)
        (when (not restart_detected)
          (awesome.register_xproperty "awesome_restart_check" "boolean")
          (set restart_detected (awesome.get_xproperty "awesome_restart_check"))
          (awesome.set_xproperty "awesome_restart_check" true))
        restart_detected))

(when (not (restart?))
  (do
    (awful.spawn "/home/markwoodhall/src/mark/usenext/target/release/usenext")
    (awful.spawn "slack")
    (awful.spawn "thunderbird")
    (awful.spawn "google-chrome-stable")))
