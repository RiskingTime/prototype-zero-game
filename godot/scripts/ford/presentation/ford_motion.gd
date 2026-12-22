extends RefCounted
# Only independently approved role-bound animation media may be loaded.
const INDEX := "res://private/ford/motion/index.json"
const ACTORS := {
    "camp.mara":"b5c8d7657d2a673e1166564a85c7b5b8b91919f3945c3125ba9a9752c3999db5",
    "camp.bracken":"0f3b2f4e066f73f08d0b1db4de06c8809c5bc624052840c8ba99a89dba3491dc",
    "ford.grey1":"d9a6bf441806d6e664efd76bb12eb5f935bce1c0c807914bb73275dde91dfba3",
    "ford.grey2":"aeb833dc265b1a6826ed525c17d64f7a181445f434a37e8fd733821ce1defbe1",
    "ford.large":"73607c4180d197e41ee8be6111f960cdf9a751fd2c44a0ea85424efa33b52caf"}
static func load_bank() -> Dictionary:
    if not FileAccess.file_exists(INDEX): return {}
    var index = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
    if not index is Dictionary: return {}
    var roles = JSON.parse_string(FileAccess.get_file_as_string("res://private/ford/roles.json"))
    if not roles is Dictionary: return {}
    var result := {}
    for key in index:
        var fields: PackedStringArray = str(key).split("/")
        if fields.size()!=3 or not ACTORS.has(fields[0]) or fields[1] not in ["walk","run","bite","hit","miss"] or fields[2] not in ["S","SW","W","NW","N","NE","E","SE"]: continue
        if roles.get(fields[0])!=ACTORS[fields[0]]: continue
        if fields[1] in ["bite","hit","miss"] and fields[0]=="camp.mara": continue
        var rec = index[key]
        if not rec is Dictionary: continue
        var digest := str(rec.get("sha256",""))
        if digest.length()!=64 or not digest.is_valid_hex_number(): continue
        if rec.get("source_sha256")!=ACTORS[fields[0]]: continue
        var path := "res://private/ford/motion/"+digest+".bin"
        if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=digest: continue
        var image := Image.new()
        if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path))!=OK or image.get_size()!=Vector2i(1024,512): continue
        var duration := float(rec.get("duration",0))
        if duration<0.4 or duration>2.0: continue
        var contacts := PackedInt32Array()
        for i in 32:
            var cell := image.get_region(Rect2i((i%8)*128,floori(i/8.0)*128,128,128))
            var sole := 108
            for y in range(127,63,-1):
                var found := false
                for x in 128:
                    if cell.get_pixel(x,y).a>0.25:
                        sole=y+1
                        found=true
                        break
                if found: break
            contacts.append(sole)
        var timing: Array = rec.get("timing",[])
        var contact := float(rec.get("contact_normalized") if rec.get("contact_normalized")!=null else 0.52)
        if not timing.is_empty() and (fields[1]!="bite" or timing.size()!=7 or contact<0.0 or contact>1.0): continue
        result[key]={"atlas":ImageTexture.create_from_image(image),"duration":duration,"contacts":contacts,"ground_y":int(rec.get("ground_y",0)),"timing":timing,"contact":contact}
    return result
