# Finestra di installazione, letta da dmgbuild. I nomi li scrive il Finder in nero:
# sotto, in sfondo.png, l arancione resta chiaro per farli leggere.
import os
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
background = defines["sfondo"]
format = "UDZO"
default_view = "icon-view"
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
window_rect = ((200, 200), (760, 540))  # 32 di barra del titolo; quella del percorso, se c e, ne copre altri 30
icon_size = 128
text_size = 16  # il massimo: la distanza dal nome e fissa nel Finder, cosi pesa meno
icon_locations = {os.path.basename(app): (140, 246), "Applications": (574, 246)}
# Niente hide_extensions: scrive un attributo sull app e la firma non regge piu.
