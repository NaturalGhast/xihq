# Your own action icons

Spells, abilities, weapon skills, general actions and macros can show a picture of your own instead of
their round glyph. XI:HQ comes with none: bring your own.

Your picture shows on the hotbars, in Actions & Traits and in the macro list. If its file is gone or
isn't a picture, the glyph comes back.

## The icons folder

```
Ashita\config\addons\xihq\icons\
```

Put PNG, JPG or BMP files there. Make folders inside it to sort them (`Magic\White`, `Weapon Skills`, ...).
Square pictures look best; they're drawn at up to 128 x 128.

## Set an icon

- **Actions & Traits** (P) or a **hotbar slot**: right-click it, then **Set icon...**
- **Macro editor**: click the macro's icon at the top left.

The **Icon** window opens on the icons folder. Click a folder to open it, **Back** or the path at the top
to go up. Click a picture to set it.

To go back to the glyph, right-click and choose **Reset icon**, or use **Reset icon** in the Icon window.

## Import pictures

**Import image...** in the Icon window opens the system's Open box. Pick one or more pictures: they're
copied into the folder the Icon window shows, and the first is set. A name already there gets ` (2)`.

The game keeps running while the box is open. If you play full screen and don't see the box, Alt+Tab to
it. This works under Wine too.

**New folder** makes a folder where you are; **Refresh** reads the folder again after you add files
yourself.

## Where it's kept

In XI:HQ's settings, by the file's path under the icons folder: a macro keeps its own, the rest are kept
per action. Moving or renaming a file there means setting it again.

Icons brought over from XIUI (see [Hotbars](hotbars.md)) go in its `XIUI` folder. An item's icon from
XIUI shows as the game's own picture of that item.
