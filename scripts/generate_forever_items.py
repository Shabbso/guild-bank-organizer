#!/usr/bin/env python3
"""Generate the item eligibility index and profession routes for pinned Forever tables."""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path
import re


BUILD = "1.60.1.71542"
SHA256 = {
    "Item": "f7c180615ed4d4f25087c22777a81eda38f51009f501d9d9a6d79c5335d48b40",
    "ItemClass": "f1fc0772fa4e98bfa53aaef6efbb390d46b2d96cdb2cd85a064254b4b243b1fb",
    "ItemSparse": "70118f98c1cf53da4b47ae02eb440d274f0bfa1c896e76cf00f2e58647eef33d",
    "ItemSubClass": "b780c3fd8b6ef227c31164f42db2ee8ba94454461fa858b8590c98a1929e6c6f",
    "SkillLine": "f3867d43ab42d1f5278e6e5028d0151bc06e4ef8e5cbd790a20df6ee57aa654d",
    "SkillLineAbility": "daaf05cbf00eeabc75701fbfb294bc679734a046bbcf13a1e3fd1881ead41603",
    "SpellEffect": "3166bf0ce3662af9c8ea1ef3f6646c1d6ee6dc971335012384cc8f4af6421ebf",
    "SpellName": "d4ab65a6d1be2bb58a415f79fa7785b537bb4fa84052ddc1fa4181127f280fd4",
    "SpellReagents": "b05539ed4915eed4dd1c1e78c5f8c5d5ea1cc80cd41dc13354a7f79c2727177b",
}
PLACEHOLDER = re.compile(
    r"\b(?:deprecated|obsolete|placeholder|unused|nyi|not implemented|test|testing|"
    r"dnt|internal|debug|do not use|delete me|template item)\b"
    r"|[\[(](?:ph|tmp)[\])]|^\s*(?:zz|monster\s*-|gm\b|developer\b)",
    re.IGNORECASE,
)
TRANSFERABLE_BONDING = {"0", "2", "3"}  # Unbound, bind on equip, bind on use.
ALCHEMY, ENGINEERING = 171, 202
PROFESSION_ROOTS = {129, 164, 165, ALCHEMY, 182, 185, 186, 197, ENGINEERING, 333, 356, 393}
CREATE_ITEM_EFFECTS = {"24", "157"}
ENCHANT_ITEM_EFFECTS = {"53", "54", "92", "156"}
ALCHEMY_CONSUMABLE = re.compile(r"^(?:Potion|Elixir|Flask|Draught)\b", re.IGNORECASE)
# Shared-use exceptions reviewed against specific launch recipes. Vials are
# conventional Alchemy supplies; these oils are crafted by Alchemy.
ALCHEMY_VIALS = {
    3371: "Empty Vial", 3372: "Leaded Vial", 8925: "Crystal Vial", 18256: "Imbued Vial",
}
ALCHEMY_OILS = {
    3824: "Shadow Oil", 3829: "Frost Oil", 6370: "Blackmouth Oil", 6371: "Fire Oil",
    8956: "Oil of Immolation", 13423: "Stonescale Oil",
}
REVIEWED_ALCHEMY_SUPPLIES = ALCHEMY_VIALS | ALCHEMY_OILS
# Display examples are reviewed against their exact Forever ID, name and metadata.
EXAMPLES = {
    "armor": [(274490, "Centaur Hoofwarmers", 4, 2)],
    "weapons": [(2849, "Bronze Axe", 2, 0)],
    "bags": [(4238, "Linen Bag", 1, 0)],
    "cloth": [(2589, "Linen Cloth", 7, 5)],
    "enchanting": [(10940, "Strange Dust", 7, 12)],
    "food": [(2679, "Charred Wolf Meat", 0, 5)],
    "fish": [(6291, "Raw Brilliant Smallfish", 7, 8)],
    "herbs": [(2447, "Peacebloom", 7, 9)],
    "alchemy": [(118, "Minor Healing Potion", 0, 1), (3371, "Empty Vial", 7, 11),
                (6370, "Blackmouth Oil", 7, 11)],
    "engineering": [(4359, "Handful of Copper Bolts", 7, 1), (260784, "SAF-T Tabs", 7, 1)],
    "ore": [(2770, "Copper Ore", 7, 7)],
    "leather": [(2318, "Light Leather", 7, 6)],
    "first_aid": [(1251, "Linen Bandage", 0, 7)],
}


def read_table(directory, name):
    path = directory / f"{name}.csv"
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != SHA256[name]:
        raise ValueError(f"{name} SHA-256 differs from the {BUILD} enUS pin: {digest}")
    with path.open(newline="", encoding="utf-8-sig") as source:
        records = {}
        for row in csv.DictReader(source):
            item_id = int(row["ID"])
            if item_id <= 0 or item_id in records:
                raise ValueError(f"{name} contains an invalid or duplicate ID: {item_id}")
            records[item_id] = row
    return records


def check_record(item, sparse, valid_subclasses):
    if item is None:
        return "missing_item"
    if sparse is None:
        return "missing_itemsparse"
    name = sparse["Display_lang"].strip()
    if not name or PLACEHOLDER.search(name):
        return "placeholder_or_obsolete"
    if (item["ClassID"], item["SubclassID"]) not in valid_subclasses:
        return "unrecognized_subclass"
    if sparse["Bonding"] not in TRANSFERABLE_BONDING:
        return "excluded_binding"
    if item["ClassID"] in {"12", "17", "18"}:
        return "outside_beta_item_classes"
    return "candidate"


def profession_graph(input_dir, items, sparse):
    skill_lines = read_table(input_dir, "SkillLine")
    roots = {key: key for key in PROFESSION_ROOTS if key in skill_lines}
    roots.update({
        key: int(row["ParentSkillLineID"]) for key, row in skill_lines.items()
        if int(row["ParentSkillLineID"]) in PROFESSION_ROOTS
    })
    spells = read_table(input_dir, "SpellName")
    skills_by_spell = defaultdict(set)
    for row in read_table(input_dir, "SkillLineAbility").values():
        skill = roots.get(int(row["SkillLine"]))
        spell = int(row["Spell"])
        name = spells.get(spell, {}).get("Name_lang", "").strip()
        if skill and int(row["TradeSkillCategoryID"]) > 0 and name and not PLACEHOLDER.search(name):
            skills_by_spell[spell].add(skill)

    products_by_spell = defaultdict(set)
    recognized_recipes = set()
    outputs = {key for key in items.keys() & sparse.keys()
               if sparse[key]["Display_lang"].strip() and not PLACEHOLDER.search(sparse[key]["Display_lang"])}
    for row in read_table(input_dir, "SpellEffect").values():
        spell = int(row["SpellID"])
        if spell not in skills_by_spell or row["DifficultyID"] != "0":
            continue
        product = int(row["EffectItemType"])
        if row["Effect"] in CREATE_ITEM_EFFECTS and product in outputs:
            products_by_spell[spell].add(product)
            recognized_recipes.add(spell)
        elif row["Effect"] in ENCHANT_ITEM_EFFECTS:
            recognized_recipes.add(spell)

    reagents, products = defaultdict(lambda: defaultdict(set)), defaultdict(lambda: defaultdict(set))
    for row in read_table(input_dir, "SpellReagents").values():
        spell = int(row["SpellID"])
        if spell not in recognized_recipes:
            continue
        for slot in range(8):
            item_id = int(row[f"Reagent_{slot}"])
            if item_id > 0 and int(row[f"ReagentCount_{slot}"]) > 0:
                for skill in skills_by_spell[spell]:
                    reagents[item_id][skill].add(spell)
    for spell, item_ids in products_by_spell.items():
        for item_id in item_ids:
            for skill in skills_by_spell[spell]:
                products[item_id][skill].add(spell)
    return reagents, products


def profession_routes(candidates, items, sparse, reagents, products):
    routes = {}
    for key in candidates:
        used = reagents.get(key, {})
        made = products.get(key, {})
        item_type = (items[key]["ClassID"], items[key]["SubclassID"])
        if key in REVIEWED_ALCHEMY_SUPPLIES:
            expected_name = REVIEWED_ALCHEMY_SUPPLIES[key]
            evidence = used if key in ALCHEMY_VIALS else made
            if sparse[key]["Display_lang"] != expected_name or ALCHEMY not in evidence:
                raise ValueError(f"Recheck the reviewed Alchemy route for {key} ({expected_name})")
            routes[key] = ("alchemy", "reviewed_alchemy_supply", evidence[ALCHEMY])
        elif item_type in {("7", "11"), ("15", "1")} and set(used) == {ALCHEMY}:
            routes[key] = ("alchemy", "alchemy_only_reagent", used[ALCHEMY])
        elif (item_type in {("0", "8"), ("0", "13")} and ALCHEMY in made
              and ALCHEMY_CONSUMABLE.search(sparse[key]["Display_lang"])):
            routes[key] = ("alchemy", "alchemy_product", made[ALCHEMY])
        elif item_type in {("7", "1"), ("0", "0"), ("0", "14")} and ENGINEERING in made:
            routes[key] = ("engineering", "engineering_product", made[ENGINEERING])
        elif item_type == ("7", "1") and set(used) == {ENGINEERING}:
            routes[key] = ("engineering", "engineering_only_reagent", used[ENGINEERING])
    if not REVIEWED_ALCHEMY_SUPPLIES.keys() <= routes.keys():
        raise ValueError("A reviewed Alchemy ID failed the Forever item audit")
    return routes


def ranges(ids):
    result = []
    for item_id in ids:
        if result and result[-1][1] + 1 == item_id:
            result[-1] = (result[-1][0], item_id)
        else:
            result.append((item_id, item_id))
    return result


def generate(input_dir, output, audit):
    items = read_table(input_dir, "Item")
    sparse = read_table(input_dir, "ItemSparse")
    classes = {row["ClassID"] for row in read_table(input_dir, "ItemClass").values()}
    subclasses = read_table(input_dir, "ItemSubClass")
    valid_subclasses = {
        (row["ClassID"], row["SubClassID"])
        for row in subclasses.values() if row["ClassID"] in classes
    }
    decisions = {
        item_id: check_record(items.get(item_id), sparse.get(item_id), valid_subclasses)
        for item_id in sorted(items.keys() | sparse.keys())
    }
    candidates = [item_id for item_id, decision in decisions.items() if decision == "candidate"]
    reagents, products = profession_graph(input_dir, items, sparse)
    routes = profession_routes(candidates, items, sparse, reagents, products)
    examples = {}
    for category, entries in EXAMPLES.items():
        examples[category] = {}
        for item_id, name, item_class, item_subclass in entries:
            item = items[item_id]
            if (decisions[item_id], sparse[item_id]["Display_lang"], item["ClassID"], item["SubclassID"]) != (
                "candidate", name, str(item_class), str(item_subclass)
            ):
                raise ValueError(f"Recheck the {category} example {item_id} against the pinned tables")
            examples[category][item_id] = name

    lines = [
        "local _, GBO = ...",
        "",
        "-- Generated by scripts/generate_forever_items.py from pinned WoW Forever DB2 exports.",
        f'GBO.foreverItemBuild = "{BUILD}"',
        f"GBO.foreverItemCount = {len(candidates)}",
        "GBO.foreverItemRanges = {",
    ]
    item_ranges = ranges(candidates)
    for index in range(0, len(item_ranges), 8):
        lines.append("    " + ", ".join(f"{first}, {last}" for first, last in item_ranges[index:index + 8]) + ",")
    lines.extend(["}", "GBO.foreverProfessionRoutes = {"])
    for key, (category, reason, _) in routes.items():
        lines.append(f'    [{key}] = {{ "{category}", "{reason}" }},')
    lines.extend(["}", "GBO.foreverExamples = {"])
    for category, entries in examples.items():
        serialized = ", ".join(f"[{item_id}] = {json.dumps(name, ensure_ascii=False)}" for item_id, name in entries.items())
        lines.append(f"    {category} = {{ {serialized} }},")
    lines.extend(["}", ""])
    output.write_text("\n".join(lines), encoding="utf-8")

    if audit:
        with audit.open("w", newline="", encoding="utf-8") as handle:
            writer = csv.writer(handle, lineterminator="\n")
            writer.writerow([
                "item_id", "class_id", "subclass_id", "bonding", "decision",
                "profession_category", "profession_evidence", "supporting_spells",
                "reagent_skill_lines", "product_skill_lines",
            ])
            for item_id, decision in decisions.items():
                item = items.get(item_id, {})
                entry = sparse.get(item_id, {})
                category, reason, spells = routes.get(item_id, ("", "", ()))
                writer.writerow([
                    item_id, item.get("ClassID", ""), item.get("SubclassID", ""),
                    entry.get("Bonding", ""), decision,
                    category, reason, " ".join(map(str, sorted(spells))),
                    " ".join(map(str, sorted(reagents.get(item_id, {})))),
                    " ".join(map(str, sorted(products.get(item_id, {})))),
                ])
    print(json.dumps({
        "build": BUILD, "itemRows": len(items), "sparseRows": len(sparse),
        "ranges": len(item_ranges), "decisions": dict(Counter(decisions.values())),
        "professionRoutes": dict(Counter(category for category, _, _ in routes.values())),
    }, sort_keys=True))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input_dir", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--audit", type=Path)
    args = parser.parse_args()
    generate(args.input_dir, args.output, args.audit)
