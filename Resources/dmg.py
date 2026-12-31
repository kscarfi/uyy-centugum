# Installer window for dmgbuild. build.sh passes the paths with -D.
import os
import unicodedata
app = defines["app"]
name = os.path.basename(app)
files = [app]
symlinks = {"Uygulamalar": "/Applications"}
icon = defines["icon"]
background = defines["background"]
format = "UDZO"
window_rect = ((240, 160), (660, 448))
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
icon_size = 128
text_size = 13
# The disk keeps "ğ" as two characters, and Finder looks icons up by that spelling.
icon_locations = {unicodedata.normalize("NFD", name): (180, 205), "Uygulamalar": (480, 205)}
# No hide_extensions: it writes FinderInfo on the app, which breaks strict signature checks.
