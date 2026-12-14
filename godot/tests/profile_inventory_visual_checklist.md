# Stage 24 visual review checklist (AC12)

Compare each capture with James's approved references in Prototype-Zero-Profile-Inventory.zip (sha256 6e96ec30…634f): Profile-A.png and Inventory.png, both 1440 × 960. The references use demonstration data, including a side-braid portrait, a sample Cleric, an Ivory Tunic and extra scrolls. Judge the layout, not the sample content.

## Producing the captures

Run this once for each size (1280x800, 1440x960, 1920x1080) on the exact head under review:

    xvfb-run -a -s "-screen 0 1440x960x24" godot --path godot --rendering-driver opengl3 \
        --resolution 1440x960 --script res://tests/profile_inventory_visual.gd -- --out=/abs/dir --tag=1440x960

Each run writes nine PNGs and prints `VISUAL SUMMARY <size>: N measured issues`. It exits 1 if it measured any issue.

| Scene | What it shows |
|---|---|
| camp_profile, camp_inventory | the classless protagonist (Human, Female, portrait slot 1) |
| cleric_profile, wizard_profile, knight_profile | battlefield Profile for three of the four heroes |
| cleric_inventory_holy_staff | the Holy Staff selected, with its comparison |
| cleric_inventory_focus_description | keyboard focus on the right-most item and its description |
| wizard_inventory_spells | the Spells filter with prepared spells |
| knight_inventory_east | the preview after rotating twice (East) |

The script measures three things:
- controls outside the window;
- overlapping buttons;
- ellipsised or cut-off text.

It also checks two things on every page:
- keyboard focus traversal reaches every enabled button;
- the focus description stays inside the window.

## Human checks (record pass or fail per size)

**Profile**
1. The page heading, the active tab and the Back target are correct.
2. The portrait sits at left, with name, identity and HP bar beneath it. The AC, MR, Attack and Initiative roll tiles sit under the portrait. The attribute rows sit on the right, then Offense and Defense & Mobility, then Prepared Spells.
3. Profile has no equipment slots, full-body preview or appearance controls.
4. The classless protagonist shows honest empty values and no invented class, HP or attributes.
5. Battle heroes use their own sprite bust. Nothing suggests Alden, Mara or Tovan.
6. Hover and keyboard focus explain each value. The explanation box stays readable and does not hide the value it explains.

**Inventory**

7. The six slots read top to bottom. Left: Main Hand, Helm, Armor, Gloves, Belt, Boots. Right: Off Hand, Amulet, Clothing, Cloak, Legwear, Ring.
8. The preview is centred, with arrows and a facing label. The protagonist shows "Preview unavailable".
9. The appearance row, the prepared spells, the category tabs, the sort control, the item grid and the detail panel follow the reference order.
10. Item tiles show either an icon or a neutral badge. Quantities are readable. The Moon Amulet no longer shows the sun picture.
11. The Holy Staff comparison is readable:
    - Blessed Mace to Holy Staff;
    - AC +3 to +2;
    - Attack +1 to +7;
    - 1d8, Range 1 to 6, 2 AP;
    - Off Hand returns to the bag.
    
    Disabled actions show a visible reason.

**Both pages**

12. A discreet build reference stays visible at the bottom right and reads the BUILD.txt commit in exported builds.
13. Nothing is clipped or overlapping at any of the three sizes. Long item names wrap within their tiles.
14. The battlefield action sidebar is hidden behind both pages.

## Reviewer note from the ec2e136 captures

All three sizes measured 0 issues. Focusing an item in the grid shows its description in a box placed above or below the tile. The box stays clear of the comparison and the build footer (the approved correction), but in the captures it can cover the Prepared Spells slots and part of the filter row until focus moves on. This is for James's visual judgement, not a contract failure.
