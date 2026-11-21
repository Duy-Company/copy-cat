from pathlib import Path

app = Path(defines["app"])
files = [(str(app), "Copy Cat.app")]
symlinks = {"Applications": "/Applications"}
icon_locations = {"Copy Cat.app": (150, 187), "Applications": (450, 187)}
background = defines["background"]
window_rect = ((160, 160), (600, 310))
default_view = "icon-view"
show_toolbar = False
show_status_bar = False
show_pathbar = False
show_sidebar = False
icon_size = 88
text_size = 13
format = "UDZO"
