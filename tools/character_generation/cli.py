"""Offline CG-0 validation, deterministic briefs, and source drift checks."""
import argparse
import copy
import csv
import hashlib
import io
import json
from pathlib import Path, PureWindowsPath
import re
import sys

TOOL = Path(__file__).resolve().parent
ATTRS = ["STR", "DEX", "CON", "INT", "WIS"]
IDS = {"classes":"class_id","templates":"profile_id","assets":"asset_id",
       "permissions":"asset_id","items":"item_id","loadouts":"loadout_id",
       "trade_profiles":"trade_profile_id","spells":"spell_id","lineage":"lineage_id"}
PROFILES = {"art_family_id":"art_family","anatomy_profile_id":"anatomy",
            "sprite_template_id":"sprite_master","portrait_style_profile_id":"portrait_style",
            "clothing_profile_id":"clothing"}
REQUIRED_PROVENANCE = ("/identity/name","/identity/ancestry","/identity/gender",
                       "/gameplay/class_id","/gameplay/loadout_id","/gameplay/trade_profile_id",
                       "/appearance/sprite_template_id")
CONSEQUENTIAL = set(REQUIRED_PROVENANCE) | {"/gameplay/individual_scores"}
CLASS_HEADER = ["Class template ID","Class","Key attributes",*ATTRS,"Total","Status","Runtime source","Notes"]

def pointer(path, key):
    return path + "/" + str(key).replace("~","~0").replace("/","~1")

def lookup(obj, path):
    try:
        for key in path[1:].split("/"):
            key = key.replace("~1","/").replace("~0","~")
            obj = obj[int(key)] if isinstance(obj,list) else obj[key]
        return obj
    except (IndexError, KeyError, TypeError, ValueError):
        return None

def canonical(value):
    return json.dumps(value, sort_keys=True, separators=(",",":"), ensure_ascii=False, allow_nan=False)

def digest(value):
    return hashlib.sha256(canonical(value).encode("utf-8")).hexdigest()

def read_json(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError("duplicate JSON member")
            result[key] = value
        return result
    return json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique,
                      parse_constant=lambda _: (_ for _ in ()).throw(ValueError("non-finite number")))

def report(command):
    return dict(schema_version="cg-report-1",command=command,ok=True,diagnostics=[],
                runtime_eligibility={},authorization_ready=False,authorization_reasons=[],briefs=[],drift=[])

class Findings:
    def __init__(self, target):
        self.target = target
        self.entries = set()
    def add(self, code, path, severity="error"):
        self.entries.add((code,path,severity))
    def invalid(self, path):
        return any(s=="error" and (p==path or p.startswith(path+"/") or path.startswith(p+"/"))
                   for _,p,s in self.entries)
    def finish(self):
        self.target["diagnostics"] = [dict(code=c,path=p,severity=s) for c,p,s in sorted(self.entries)]
        self.target["ok"] = not any(s=="error" for _,_,s in self.entries)

def identity(row, collection):
    key = row.get(IDS[collection])
    if collection in ("assets","permissions"):
        return (key,row.get("version"))
    return key

def as_rows(value):
    return value if isinstance(value,list) else []

def duplicate_indexes(rows, collection):
    seen, duplicates = set(), set()
    for i,row in enumerate(rows):
        if not isinstance(row,dict):
            continue
        key=identity(row,collection)
        if key is None or isinstance(key,(list,dict)):
            continue
        try:
            if key in seen: duplicates.add(i)
            else: seen.add(key)
        except TypeError:
            continue
    return duplicates

def schema_check(value, schema, doc, docs, path, errors):
    """Validate the explicitly supported schema vocabulary, not arbitrary JSON Schema."""
    if "$ref" in schema:
        address, _, fragment = schema["$ref"].partition("#")
        root = docs[address] if address else doc
        target = lookup(root,fragment) if fragment else root
        return schema_check(value,target,root,docs,path,errors)
    if "anyOf" in schema:
        branches=[]
        for branch in schema["anyOf"]:
            found=[]
            schema_check(value,branch,doc,docs,path,found)
            if not found: return
            branches.append(found)
        # Nullable object unions should report the actual child's error.
        errors.extend(min(branches,key=lambda x:(sum(p==path for _,p in x),len(x))))
        return
    def fail():
        if re.search(r"/(?:starting_scores|individual_scores)/(STR|DEX|CON|INT|WIS)$",path):
            errors.append(("ATTRIBUTE_RANGE",path))
        else: errors.append(("SCHEMA_INVALID",path))
    kinds=schema.get("type",[])
    if isinstance(kinds,str): kinds=[kinds]
    types={"object":dict,"array":list,"string":str,"integer":int,"boolean":bool,"null":type(None)}
    if kinds and not any(type(value) is types[k] for k in kinds):
        fail(); return
    if "const" in schema and canonical(value)!=canonical(schema["const"]): fail(); return
    if "enum" in schema and canonical(value) not in [canonical(x) for x in schema["enum"]]: fail(); return
    if isinstance(value,str):
        if len(value)<schema.get("minLength",0) or ("pattern" in schema and not re.search(schema["pattern"],value)):
            fail()
    elif type(value) is int:
        if value<schema.get("minimum",value) or value>schema.get("maximum",value):
            fail()
        elif "/individual_scores/" in path and not 1<=value<=10: fail()
    elif isinstance(value,list):
        if len(value)<schema.get("minItems",0) or len(value)>schema.get("maxItems",len(value)):
            fail(); return
        if schema.get("uniqueItems") and len({canonical(v) for v in value})!=len(value):
            fail(); return
        collection=path.removeprefix("/catalogue/")
        duplicates=duplicate_indexes(value,collection) if collection in IDS else set()
        for i,item in enumerate(value):
            p=pointer(path,i)
            if i in duplicates:
                errors.append(("DUPLICATE_ID",pointer(p,IDS[collection])))
            elif "items" in schema:
                schema_check(item,schema["items"],doc,docs,p,errors)
    elif isinstance(value,dict):
        properties=schema.get("properties",{})
        for key in schema.get("required",[]):
            if key not in value: errors.append(("REQUIRED_FIELD",pointer(path,key)))
        for key,item in value.items():
            p=pointer(path,key)
            if key in properties: schema_check(item,properties[key],doc,docs,p,errors)
            elif schema.get("additionalProperties") is False: errors.append(("UNKNOWN_FIELD",p))
            elif isinstance(schema.get("additionalProperties"),dict):
                schema_check(item,schema["additionalProperties"],doc,docs,p,errors)
            if "propertyNames" in schema and not re.search(schema["propertyNames"]["pattern"],key):
                errors.append(("SCHEMA_INVALID",p))

def safe_path(value, base):
    if not isinstance(value,str): return False
    p=PureWindowsPath(value)
    if p.drive or p.root or value.startswith("/") or ".." in p.parts:
        return False
    try:
        (base/value).resolve().relative_to(base.resolve())
        return True
    except (ValueError,OSError,RuntimeError):
        return False

def private(value):
    if re.search(r"[\w.+%-]+@[\w.-]+\.[A-Za-z]{2,}|(?:docs|drive)\.google\.com|chatgpt\.com/(?:library|account)|account_id=",value,re.I):
        return True
    return bool(re.fullmatch(r"[A-Za-z0-9_-]{20,}",value)
                and re.search(r"[A-Za-z]",value) and re.search(r"\d",value)
                and not re.fullmatch("[0-9a-f]{64}",value) and not value.startswith("fixture_"))

def walk_strings(obj,path=""):
    if isinstance(obj,dict):
        for k,v in obj.items(): yield from walk_strings(v,pointer(path,k))
    elif isinstance(obj,list):
        for i,v in enumerate(obj): yield from walk_strings(v,pointer(path,i))
    elif isinstance(obj,str): yield path,obj

def normalized_character(character):
    result=copy.deepcopy(character)
    result["aliases"].sort()
    result["reference_manifest"].sort(key=lambda r:tuple(str(r.get(k) or "") for k in ("asset_id","version","purpose","subject_id","sha256")))
    result["asset_associations"].sort(key=lambda r:(r["asset_id"],r["version"]))
    for k in ("spell_ids","quest_ids"): result["gameplay"][k].sort()
    result["gameplay"]["holdings"].sort(key=lambda r:r["item_id"])
    result["generation"]["requested_outputs"].sort()
    result["generation"]["lineage_ids"].sort()
    return result

def check_classes(rows, approved, findings, prefix="/catalogue/classes"):
    if findings.invalid(prefix) and not isinstance(rows,list): return
    if [r.get("class_id") for r in rows if isinstance(r,dict)] != [r["class_id"] for r in approved]:
        findings.add("CLASS_TEMPLATE_DRIFT",prefix); return
    for i,(row,canonical_row) in enumerate(zip(rows,approved)):
        p=pointer(prefix,i)
        if findings.invalid(p): continue
        scores=row["starting_scores"]
        if sum(scores.values())!=25:
            findings.add("CLASS_TOTAL",p+"/starting_scores"); continue
        if row["display_name"]!=canonical_row["display_name"]:
            findings.add("CLASS_TEMPLATE_DRIFT",prefix)
        if scores!=canonical_row["starting_scores"]:
            findings.add("CLASS_TEMPLATE_DRIFT",p+"/starting_scores")
        if row["key_attributes"]!=canonical_row["key_attributes"]:
            findings.add("KEY_ATTRIBUTE_MISMATCH",p+"/key_attributes")

class Validator:
    def __init__(self,bundle,base,findings):
        self.bundle=bundle; self.base=base; self.f=findings
        self.cat=bundle["catalogue"]
        self.maps={}
        for collection,key in IDS.items():
            index={}
            for i,row in enumerate(self.cat[collection]):
                p=f"/catalogue/{collection}/{i}"
                if not self.f.invalid(p):
                    index.setdefault(identity(row,collection),row)
            self.maps[collection]=index
        self.mode=bundle["mode"]
        self.characters={c["character_id"]:c for c in bundle["characters"] if isinstance(c,dict) and isinstance(c.get("character_id"),str)}
    def add(self,code,path):
        self.f.add(code,path)
    def ref(self,collection,value,path):
        if value is None or self.f.invalid(path): return None
        if collection=="classes" and any(p=="/catalogue/classes" for _,p,_ in self.f.entries): return None
        if value not in self.maps[collection]:
            if any(isinstance(r,dict) and identity(r,collection)==value for r in self.cat[collection]): return None
            self.add("UNKNOWN_REFERENCE",path); return None
        return self.maps[collection][value]
    def source_check(self):
        for i,row in enumerate(self.bundle["source_manifest"]):
            p=f"/source_manifest/{i}"
            if self.f.invalid(p): continue
            if not safe_path(row["path"],self.base):
                self.add("ABSOLUTE_PATH",p+"/path"); continue
            try: data=(self.base/row["path"]).read_bytes()
            except OSError:
                self.add("MISSING_SOURCE",p+"/path"); continue
            if hashlib.sha256(data).hexdigest()!=row["sha256"]:
                self.add("SNAPSHOT_HASH_MISMATCH",p+"/sha256"); continue
            if row["format"]=="csv":
                try: header=next(csv.reader(io.StringIO(data.decode("utf-8-sig"))))
                except (UnicodeError, csv.Error,StopIteration): header=None
                if header!=row["expected_header"] or (row["kind"]=="class_templates" and header!=CLASS_HEADER):
                    self.add("CSV_HEADER_MISMATCH",p+"/expected_header")
            else:
                try: json.loads(data)
                except (ValueError,UnicodeError): self.add("SCHEMA_INVALID",p+"/path")
    def catalogue_checks(self):
        for i,row in enumerate(self.cat["loadouts"]):
            p=f"/catalogue/loadouts/{i}"
            if self.f.invalid(p): continue
            self.ref("classes",row["class_id"],p+"/class_id")
            for j,h in enumerate(row["holdings"]): self.ref("items",h["item_id"],f"{p}/holdings/{j}/item_id")
            for member,collection in (("spell_ids","spells"),("equipment_eligibility_ids","items")):
                for j,value in enumerate(row[member] or []): self.ref(collection,value,f"{p}/{member}/{j}")
        for i,row in enumerate(self.cat["templates"]):
            p=f"/catalogue/templates/{i}"
            if self.f.invalid(p): continue
            for member in ("art_family_id","anatomy_profile_id"):
                self.ref("templates",row[member],p+"/"+member)
            for j,a in enumerate(row["approved_input_assets"]):
                if (a["asset_id"],a["version"]) not in self.maps["assets"]:
                    self.add("UNKNOWN_REFERENCE",f"{p}/approved_input_assets/{j}/asset_id")
        for i,row in enumerate(self.cat["assets"]):
            p=f"/catalogue/assets/{i}"
            if self.f.invalid(p): continue
            if row["path"] is not None and not safe_path(row["path"],self.base): self.add("ABSOLUTE_PATH",p+"/path")
            self.sprite(row["sprite_metadata"],p+"/sprite_metadata")
            if bool(row["parent_asset_id"])!=bool(row["parent_asset_version"]) or (row["parent_asset_id"] and (row["parent_asset_id"], row["parent_asset_version"]) not in self.maps["assets"]):
                self.add("LINEAGE_MISSING",p+"/parent_asset_id")
        for i,row in enumerate(self.cat["lineage"]):
            p=f"/catalogue/lineage/{i}"
            if self.f.invalid(p): continue
            char=self.characters.get(row["character_id"])
            asset=self.maps["assets"].get((row["asset_id"],row["version"]))
            if not char or not asset or lookup(char,"/appearance/revision")!=row["appearance_revision"] or row["lineage_id"] not in as_rows(lookup(char,"/generation/lineage_ids")):
                self.add("LINEAGE_MISSING",p+"/character_id"); continue
            for j,r in enumerate(row["actual_inputs"]):
                if r not in char["reference_manifest"]: self.add("UNDECLARED_INPUT",f"{p}/actual_inputs/{j}")
    def sprite(self,m,p):
        if not m or self.f.invalid(p): return
        for field,valid in (("width",m["width"]==128),("height",m["height"]==128),("transparent",m["transparent"]),
                            ("facings",len(m["facings"])==m["expected_facing_count"]),
                            ("foot_anchor",m["foot_anchor"] is not None and all(0<=n<128 for n in m["foot_anchor"]))):
            if not valid: self.add("SPRITE_METADATA",p+"/"+field)
    def reference(self,r,p,c):
        if self.f.invalid(p): return
        if r["path"] is not None and not safe_path(r["path"],self.base):
            self.add("ABSOLUTE_PATH",p+"/path"); return
        key=(r["asset_id"],r["version"])
        assets,permissions=self.maps["assets"],list(self.maps["permissions"].values())
        # Invalid matching permission rows already have their own structural finding.
        if any(isinstance(a,dict) and a.get("asset_id")==r["asset_id"] and self.f.invalid(f"/catalogue/permissions/{j}") for j,a in enumerate(self.cat["permissions"])):
            return
        asset=assets.get(key)
        exact=[a for a in permissions if (a["asset_id"],a["version"])==key]
        if not any(k[0]==key[0] for k in assets):
            self.add("UNKNOWN_REFERENCE",p+"/asset_id"); return
        if (asset and asset["production_status"]=="rejected") or any(a["status"]=="Blocked" for a in exact):
            self.add("REFERENCE_BLOCKED",p); return
        blocked=[a for a in permissions if a["status"]=="Blocked" and a["asset_id"]!=r["asset_id"]]
        blocked += [a for a in assets.values() if (a["production_status"]=="rejected" or any(b["asset_id"]==a["asset_id"] and b["version"]==a["version"] for b in blocked)) and a["asset_id"]!=r["asset_id"]]
        if any((r["sha256"] and a.get("sha256")==r["sha256"]) or (r["source_uri"] and a.get("source_uri")==r["source_uri"]) or (r["path"] and a.get("path")==r["path"]) for a in blocked):
            self.add("BLOCKED_FILE_IDENTITY",p); return
        approved=[a for a in exact if a["status"]=="Approved" and a["sha256"]==r["sha256"] and a["source_uri"]==r["source_uri"] and a["approval_id"]==r["approval_id"] and a["approval_id"]]
        if (r["is_composite"] or (asset and asset["is_composite"])) and not approved:
            self.add("COMPOSITE_REFERENCE",p); return
        if not asset or not approved or not r["sha256"] or r["sha256"]!=asset["sha256"] or r["source_uri"]!=asset["source_uri"] or r["path"]!=asset["path"] or asset["production_status"] not in ("approved_reference","approved_game_use"):
            self.add("REFERENCE_INELIGIBLE",p); return
        if not any(s["purpose"]==r["purpose"] and s["subject_id"]==r["subject_id"] for a in approved for s in a["scopes"]) or (r["purpose"]=="same-subject identity" and (r["subject_id"]!=c["character_id"] or asset["character_id"]!=c["character_id"])):
            self.add("REFERENCE_SCOPE",p)
    def association(self,a,p,c):
        if self.f.invalid(p) or self.f.invalid(p.split("/asset_associations/")[0]+"/appearance/revision"): return
        if a["path"] is not None and not safe_path(a["path"],self.base):
            self.add("ABSOLUTE_PATH",p+"/path"); return
        master=self.maps["assets"].get((a["asset_id"],a["version"]))
        if not master:
            self.add("MISSING_ASSET",p+"/asset_id"); return
        if a["state"]=="approved_game_use" and master["production_status"]!="approved_game_use":
            self.add("ASSET_INELIGIBLE",p); return
        for member,value in (("character_id",c["character_id"]),("appearance_revision",c["appearance"]["revision"]),("role",master["role"]),("path",master["path"]),("sha256",master["sha256"]),("parent_asset_id",master["parent_asset_id"]),("parent_asset_version",master["parent_asset_version"])):
            if a[member]!=value or (member in ("character_id","appearance_revision") and master[member]!=value):
                self.add("LINEAGE_MISSING",p+"/"+member)
        self.sprite(a["sprite_metadata"],p+"/sprite_metadata")
    def character(self,c,p):
        if not isinstance(c,dict) or any(not isinstance(c.get(k),dict) for k in ("identity","appearance","gameplay","field_provenance","generation")): return
        g,a,i,prov=c["gameplay"],c["appearance"],c["identity"],c["field_provenance"]
        cls=self.ref("classes",g.get("class_id"),p+"/gameplay/class_id")
        loadout=self.ref("loadouts",g.get("loadout_id"),p+"/gameplay/loadout_id")
        if cls and loadout and loadout["class_id"]!=g["class_id"] and not self.f.invalid(p+"/gameplay/class_id"):
            self.add("UNKNOWN_REFERENCE",p+"/gameplay/loadout_id")
        self.ref("trade_profiles",g.get("trade_profile_id"),p+"/gameplay/trade_profile_id")
        for j,h in enumerate(as_rows(g.get("holdings"))):
            if isinstance(h,dict): self.ref("items",h.get("item_id"),f"{p}/gameplay/holdings/{j}/item_id")
        for j,s in enumerate(as_rows(g.get("spell_ids"))): self.ref("spells",s,f"{p}/gameplay/spell_ids/{j}")
        for member in ("starting_scores","individual_scores"):
            path=p+"/gameplay/"+member
            if g.get(member) is not None and not self.f.invalid(path):
                source=prov.get("/gameplay/"+member,{})
                if g.get("class_id") is not None: self.add("STORED_SCORES",path)
                elif member=="starting_scores" or source.get("classification") not in ("EXPLICIT","ESTABLISHED") or not source.get("source"): self.add("INFERRED_SCORES",path)
        for member,t in PROFILES.items():
            path=p+"/appearance/"+member
            template=self.ref("templates",a.get(member),path)
            if not template: continue
            if template["status"]!="Approved": self.add("TEMPLATE_INELIGIBLE",path); continue
            if template["type"]!=t or any(template[k] is not None and i.get(m) not in template[k] for k,m in (("compatible_ancestries","ancestry"),("compatible_genders","gender"))) or (t=="sprite_master" and a.get("fitting_method") not in template["fitting_methods"]):
                self.add("INCOMPATIBLE_TEMPLATE",path)
        self.sprite(a.get("sprite_metadata"),p+"/appearance/sprite_metadata")
        for field in (*REQUIRED_PROVENANCE,"/gameplay/individual_scores"):
            if lookup(c,field) is not None and field not in prov and not self.f.invalid(p+field):
                self.add("MISSING_PROVENANCE",p+field)
        for field,entry in prov.items():
            pp=pointer(p+"/field_provenance",field)
            if self.f.invalid(pp) or self.f.invalid(p+field): continue
            label,source,reason=entry["classification"],entry["source"],entry["reason"]
            value=lookup(c,field)
            if label in ("EXPLICIT","ESTABLISHED","DERIVED") and not source:
                self.add("MISSING_SOURCE",pp+"/source")
            elif label in ("PROPOSED","UNRESOLVED") and not reason or label=="UNRESOLVED" and value is not None:
                self.add("PROVENANCE_INVALID",pp)
            elif label=="DERIVED":
                match=re.fullmatch(r"catalogue:([^/]+)/(.+)",source or "")
                if not match or match[1] not in self.maps or match[2]!=value or match[2] not in self.maps[match[1]]:
                    self.add("PROVENANCE_INVALID",pp)
        for j,r in enumerate(as_rows(c.get("reference_manifest"))): self.reference(r,f"{p}/reference_manifest/{j}",c)
        for j,row in enumerate(as_rows(c.get("asset_associations"))): self.association(row,f"{p}/asset_associations/{j}",c)
        for j,lineage in enumerate(as_rows(c["generation"].get("lineage_ids"))):
            self.ref("lineage",lineage,f"{p}/generation/lineage_ids/{j}")
        auth=c["generation"].get("authorization")
        ap=p+"/generation/authorization"
        if isinstance(auth,dict) and not self.f.invalid(ap) and not self.f.invalid("/mode"):
            fixture=self.mode=="fixture"
            if auth["approver_kind"]!=("fixture" if fixture else "owner"):
                self.add("FIXTURE_AUTHORIZATION",ap+"/approver_kind")
            elif auth["approver"] is not None and (fixture != bool(re.fullmatch(r"fixture:.+",auth["approver"])) or (not fixture and auth["approver"].startswith("fixture:"))):
                self.add("FIXTURE_AUTHORIZATION",ap+"/approver")
            attempts=c["generation"].get("attempts")
            if isinstance(attempts,list) and not self.f.invalid(p+"/generation/attempts"):
                for j,attempt in enumerate(attempts):
                    for member in ("tool","unit"):
                        if attempt[member]!=auth[member]: self.add("BUDGET_UNIT_MISMATCH",f"{p}/generation/attempts/{j}/{member}")
                    if attempt["amount"]<0: self.add("SCHEMA_INVALID",f"{p}/generation/attempts/{j}/amount")
                if auth["amount"]>0 and not self.f.invalid(p+"/generation/attempts") and sum(x["amount"] for x in attempts)>auth["amount"]:
                    self.add("BUDGET_EXCEEDED",p+"/generation/attempts")
    def characters_checks(self):
        seen,aliases,briefs={},set(),set()
        for i,c in enumerate(self.bundle["characters"]):
            p=f"/characters/{i}"
            if not isinstance(c,dict) or self.f.invalid(p+"/character_id"): continue
            cid=c["character_id"]
            if self.f.invalid(p+"/revision"): continue
            key=(cid,c.get("revision"))
            if key in seen:
                self.add("DUPLICATE_ID" if seen[key]==c else "REVISION_CONFLICT",p+"/character_id"); continue
            seen[key]=c
            for j,alias in enumerate(as_rows(c.get("aliases"))):
                if not isinstance(alias,str): continue
                if alias.casefold() in aliases: self.add("DUPLICATE_ID",f"{p}/aliases/{j}")
                aliases.add(alias.casefold())
            gen=c.get("generation")
            if isinstance(gen,dict) and isinstance(gen.get("brief_id"),str):
                brief=gen["brief_id"]
                if brief in briefs: self.add("DUPLICATE_ID",p+"/generation/brief_id")
                briefs.add(brief)
            self.character(c,p)
    def output(self,report,gate):
        all_reasons=set(); briefs=[]; requested=0
        for i,c in enumerate(self.bundle["characters"]):
            p=f"/characters/{i}"
            if self.f.invalid(p):
                # Invalid records still propagate their errors to requested briefs.
                structural=True
            else: structural=False
            if not isinstance(c,dict) or not isinstance(c.get("generation"),dict): continue
            gen=c["generation"]
            g=c.get("gameplay",{})
            if not structural:
                reasons=[]
                role=g["battle_role"]
                if role!="none":
                    if role!="player": reasons.append("NPC_HP_RULE_DEFERRED")
                    loadout=self.maps["loadouts"].get(g["loadout_id"])
                    if not g["class_id"] or not loadout: reasons.append("NO_LOADOUT")
                    elif loadout["equipment_eligibility_ids"] is None or loadout["spell_ids"] is None or not loadout["spell_definitions_complete"]:
                        reasons.append("CLASS_NOT_EXECUTABLE")
                report["runtime_eligibility"][c["character_id"]]=dict(status="not_requested" if role=="none" else "ineligible" if reasons else "eligible",reasons=sorted(reasons))
            if not gen.get("brief_id") or not gen.get("requested_outputs"): continue
            requested+=1
            reasons={(code,path) for code,path,severity in self.f.entries if severity=="error" and (path.startswith(p+"/") or not path.startswith("/characters/"))}
            auth=gen.get("authorization"); ap=p+"/generation/authorization"
            if not any(severity=="error" and (path.startswith(p+"/") or path==p) and code in ("SCHEMA_INVALID","UNKNOWN_FIELD","REQUIRED_FIELD","ATTRIBUTE_RANGE","STORED_SCORES","INFERRED_SCORES","REVISION_CONFLICT","DUPLICATE_ID") for code,path,severity in self.f.entries):
                normal=normalized_character(c)
                spec=digest({k:v for k,v in normal.items() if k!="generation"})
                refs=digest(normal["reference_manifest"])
                if auth is None: reasons.add(("BUDGET_CAP_MISSING",ap))
                else:
                    for key,cond,code in (("amount",auth["amount"]<=0,"BUDGET_CAP_MISSING"),("approver",auth["approver"] is None,"APPROVER_MISSING"),("approval_evidence",auth["approval_evidence"] is None,"MISSING_SOURCE"),("spec_sha256",auth["spec_sha256"]!=spec,"STALE_APPROVAL"),("reference_manifest_sha256",auth["reference_manifest_sha256"]!=refs,"STALE_APPROVAL"),("brief_id",auth["brief_id"]!=gen["brief_id"],"STALE_APPROVAL")):
                        if cond: reasons.add((code,ap+"/"+key))
                for field,entry in c["field_provenance"].items():
                    if field in CONSEQUENTIAL and entry["classification"]=="UNRESOLVED":
                        reasons.add(("UNRESOLVED_CONSEQUENTIAL_FACT",pointer(p+"/field_provenance",field)))
                # Reasons and digests aren't permission to execute a generator.
                briefs.append(dict(brief_id=gen["brief_id"],character_id=c["character_id"],fixture=self.mode=="fixture",
                    generation_authorized=self.mode=="local_snapshot" and not reasons,
                    authorization_ready=not reasons,authorization_reasons=reason_list(reasons),spec_sha256=spec,
                    reference_manifest_sha256=refs,derived_scores=(self.maps["classes"].get(g["class_id"]) or {}).get("starting_scores"),character=normal))
            all_reasons.update(reasons)
        if not requested: all_reasons.add(("NO_BRIEF","/characters"))
        ready=bool(requested) and not all_reasons and not self.f.entries
        report["authorization_ready"]=ready
        report["authorization_reasons"]=reason_list(all_reasons)
        if gate and not ready: self.add("AUTH_NOT_READY","/characters")
        if report["command"]=="compile" and not any(s=="error" for _,_,s in self.f.entries):
            report["briefs"]=sorted(briefs,key=lambda b:b["brief_id"])

def reason_list(reasons):
    return [dict(code=c,path=p) for c,p in sorted(reasons)]

def check_bundle(bundle,base,output,gate):
    f=Findings(output)
    schemas=[read_json(TOOL/"schema"/name) for name in ("bundle-1.json","character-1.json")]
    problems=[]
    schema_check(bundle,schemas[0],schemas[0],{s["$id"]:s for s in schemas},"",problems)
    for code,path in problems: f.add(code,path)
    core= isinstance(bundle,dict) and all(k in bundle for k in ("catalogue","characters","source_manifest","mode"))
    core=core and isinstance(bundle["catalogue"],dict) and all(isinstance(bundle["catalogue"].get(k),list) for k in IDS) and isinstance(bundle["characters"],list) and isinstance(bundle["source_manifest"],list)
    if core:
        if bundle["mode"]=="fixture":
            for path,value in walk_strings(bundle):
                if private(value): f.add("PRIVATE_SOURCE",path)
        approved=read_json(TOOL/"catalogue.v1.json")["classes"]
        check_classes(bundle["catalogue"]["classes"],approved,f)
        validator=Validator(bundle,base,f)
        if not any(code=="PRIVATE_SOURCE" for code,_,_ in f.entries): validator.source_check()
        validator.catalogue_checks()
        validator.characters_checks()
        validator.output(output,gate)
    f.finish()

def parse_constant(source,name):
    matches=list(re.finditer(r"(?m)^const "+re.escape(name)+r"\s*:=\s*",source))
    if len(matches)!=1: raise ValueError("missing or duplicate constant")
    tail=source[matches[0].end():]
    # Constants admitted by this parser are bounded JSON literals only.
    # Locate the balanced closing delimiter while respecting JSON strings.
    if not tail or tail[0] not in "[{": raise ValueError("nonliteral constant")
    stack=[]; quoted=False; escaped=False
    for i,ch in enumerate(tail):
        if quoted:
            if escaped: escaped=False
            elif ch=="\\": escaped=True
            elif ch=='"': quoted=False
        elif ch=='"': quoted=True
        elif ch in "[{": stack.append(ch)
        elif ch in "]}":
            if not stack or stack.pop()!=("[" if ch=="]" else "{"): raise ValueError("unbalanced")
            if not stack:
                literal=tail[:i+1]
                if tail[i+1:].split("\n",1)[0].strip(): raise ValueError("nonliteral suffix")
                break
    else: raise ValueError("unclosed literal")
    def unique(pairs):
        d={}
        for k,v in pairs:
            if k in d: raise ValueError("duplicate GDScript key")
            d[k]=v
        return d
    return json.loads(re.sub(r",\s*([}\]])",r"\1",literal),object_pairs_hook=unique)

def parse_options(path):
    source=path.read_text(encoding="utf-8")
    classes=parse_constant(source,"CLASSES")
    keys=parse_constant(source,"CLASS_ATTRIBUTES")
    scores=parse_constant(source,"STARTING_SCORES")
    if not isinstance(classes,list) or len(classes)!=10 or len(set(classes))!=10 or set(keys)!=set(classes) or set(scores)!=set(classes):
        raise ValueError("unrecognized class table shape")
    if any(not isinstance(row,list) or len(row)!=5 or any(type(x) is not int for x in row) for row in scores.values()):
        raise ValueError("invalid score vector")
    if any(not isinstance(row,list) or any(x not in ATTRS for x in row) for row in keys.values()):
        raise ValueError("invalid key attributes")
    return [dict(class_id="class."+name.lower(),display_name=name,key_attributes=keys[name],starting_scores=dict(zip(ATTRS,scores[name]))) for name in classes]

HEROES={"K":"Knight","A":"Archer","W":"Wizard","C":"Cleric"}
def parse_heroes(path,options):
    text=path.read_text(encoding="utf-8")
    calls=re.findall(r'(?m)^\s*_add\(\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,\s*"hero"\s*,\s*\d+\s*,\s*(\[[^\]]*\]|Options\.starting_scores\("[^"]+"\))\s*,',text)
    # Count hero declarations independently so a malformed fifth row cannot disappear.
    hero_count=len(re.findall(r'(?m)^\s*_add\([^\n]*"hero"',text))
    if hero_count!=4 or len(calls)!=4 or [x[0] for x in calls]!=list(HEROES):
        raise ValueError("unrecognized hero calls")
    result={}
    by_name={x["display_name"]:x["starting_scores"] for x in options}
    for unit,name,value in calls:
        if HEROES[unit]!=name: raise ValueError("hero/class mapping")
        if value.startswith("["):
            vector=json.loads(value)
            if not isinstance(vector,list) or len(vector)!=5 or any(type(x) is not int for x in vector):
                raise ValueError("invalid hero vector")
            result[unit]=dict(zip(ATTRS,vector))
        else:
            if value!='Options.starting_scores("'+name+'")': raise ValueError("incorrect class call")
            result[unit]=by_name[name]
    return result

def drift(bundle,repo,output):
    f=Findings(output)
    def parse(path,fn):
        try: return fn()
        except (OSError,ValueError,TypeError,KeyError,AttributeError):
            f.add("DRIFT_PARSE_ERROR",path); return None
    canonical_rows=parse("/drift/character_options",lambda:read_json(repo/"tools/character_generation/catalogue.v1.json")["classes"])
    options=parse("/drift/character_options",lambda:parse_options(repo/"godot/scripts/character_options.gd"))
    heroes=parse("/drift/encounter_rules",lambda:parse_heroes(repo/"godot/scripts/encounter_rules.gd",options)) if options else None
    def allowlist():
        data=read_json(repo/"tools/character_generation/known_drift.v1.json")
        if set(data)!={"schema_version","entries"} or data["schema_version"]!="cg-known-drift-1" or not isinstance(data["entries"],list): raise ValueError("allowlist shape")
        seen=set()
        for row in data["entries"]:
            if set(row)!={"unit","expected","actual"} or row["unit"] not in HEROES or row["unit"] in seen: raise ValueError("allowlist entry")
            seen.add(row["unit"])
            for member in ("expected","actual"):
                scores=row[member]
                if set(scores)!=set(ATTRS) or any(type(x) is not int for x in scores.values()): raise ValueError("allowlist scores")
        return data["entries"]
    entries=parse("/drift/allowlist",allowlist)
    if f.entries: f.finish(); return
    approved=read_json(TOOL/"catalogue.v1.json")["classes"]
    schemas=[read_json(TOOL/"schema"/name) for name in ("bundle-1.json","character-1.json")]
    issues=[]
    schema_check(bundle,schemas[0],schemas[0],{s["$id"]:s for s in schemas},"",issues)
    for c,p in issues: f.add(c,p)
    if f.entries: f.finish(); return
    check_classes(canonical_rows,approved,f)
    check_classes(bundle["catalogue"]["classes"],approved,f)
    check_classes(options,approved,f)
    if f.entries: f.finish(); return
    expected={r["display_name"]:r["starting_scores"] for r in approved}
    used=set()
    def finding(code,path,want,actual,severity="error"):
        f.add(code,path,severity)
        output["drift"].append(dict(code=code,path=path,expected=want,actual=actual))
    for unit,name in HEROES.items():
        want,actual=expected[name],heroes[unit]
        if want==actual: continue
        match=next((i for i,e in enumerate(entries) if e==dict(unit=unit,expected=want,actual=actual)),None)
        if match is not None:
            used.add(match); finding("KNOWN_LEGACY_DRIFT","/drift/units/"+unit,want,actual,"info")
        else: finding("LEGACY_DRIFT_NEW","/drift/units/"+unit,want,actual)
    for i,e in enumerate(entries):
        if i not in used: finding("STALE_DRIFT_ALLOWLIST",f"/drift/allowlist/{i}",expected[HEROES[e["unit"]]],heroes[e["unit"]])
    output["drift"].sort(key=lambda d:(d["code"],d["path"]))
    f.finish()

def main(argv=None):
    parser=argparse.ArgumentParser(description=__doc__)
    subs=parser.add_subparsers(dest="command",required=True)
    for command in ("validate","compile","drift"):
        sub=subs.add_parser(command)
        sub.add_argument("--bundle",required=True,type=Path)
        if command=="drift": sub.add_argument("--repo-root",required=True,type=Path)
        else: sub.add_argument("--require-authorization-ready",action="store_true")
    args=parser.parse_args(argv)
    result=report(args.command)
    try: bundle=read_json(args.bundle)
    except (OSError,ValueError,UnicodeError):
        f=Findings(result); f.add("SCHEMA_INVALID",""); f.finish()
    else:
        try:
            if args.command=="drift": drift(bundle,args.repo_root,result)
            else: check_bundle(bundle,args.bundle.parent,result,args.require_authorization_ready)
        except Exception:
            # Do not expose host paths, private values or exception detail in the report.
            print("CG-0 internal validation error",file=sys.stderr)
            return 2
    print(canonical(result))
    return 0 if result["ok"] else 1

if __name__=="__main__":
    raise SystemExit(main())
