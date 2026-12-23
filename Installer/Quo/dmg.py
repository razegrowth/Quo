# The layout of Quo's disk image, for dmgbuild, as Search's is one folder up.
# build.sh passes the paths in with -D.
#
# The places here are the ones Installer/Quo/background.swift draws around:
# change one, change the other.

import os.path
import subprocess

app = defines["app"]
name = os.path.basename(app)

# LZMA, which every macOS Quo runs on can open, and the picture stored plain
# for it to squeeze: a smaller download than UDZO without any picture.
format = "ULMO"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines["icon"]                  # the mounted volume wears the app's icon
background = defines["background"]
subprocess.run(["/usr/bin/tiffutil", "-none", background, "-out", background + ".plain.tiff"],
               check=True, capture_output=True)
background += ".plain.tiff"

# 720 x 520 of content under a title bar of about 32.
window_rect = ((200, 160), (720, 552))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
sidebar_width = 0

arrange_by = None
icon_size = 128
text_size = 13
label_pos = "bottom"
icon_locations = {
    name: (331, 274),
    "Applications": (561, 274),
    # What the Finder hides, unless someone has it show hidden files (⇧⌘.):
    # then these stood in the window beside the app. Well below it instead.
    ".background.tiff": (120, 1000),
    ".VolumeIcon.icns": (280, 1000),
    ".DS_Store": (440, 1000),
    ".fseventsd": (600, 1000),
    ".Trashes": (760, 1000),
}
