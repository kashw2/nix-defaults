import json
import os
import sys
import urllib.error
import urllib.request

with open(os.environ["ONEUPTIME_PROVISIONING_MANIFEST"]) as file:
    kinds = json.load(file)


class Missing(Exception):
    pass


def post(path, body, project=None):
    headers = {"Content-Type": "application/json", "Authorization": f"Bearer {token}"}
    if project:
        headers["projectid"] = project
    url = f"{os.environ['ONEUPTIME_URL']}/api/{path}"
    request = urllib.request.Request(url, json.dumps(body).encode(), headers)
    try:
        with urllib.request.urlopen(request) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        sys.exit(f"provisioning: POST {path} answered {error.code}: {error.read().decode()}")


def find(kind, value, select=()):
    """The project a record belongs to, and the record if it exists."""
    entry = kinds.get(kind, {})
    project = entry.get("project") and find_id("project", entry["project"])
    query = {entry.get("identifier", "name"): value}
    select = {field: True for field in ["_id", *select]}
    body = {"query": query, "select": select, "limit": 1, "skip": 0}
    return project, next(iter(post(f"{kind}/get-list", body, project)["data"]), None)


def find_id(kind, value):
    _, record = find(kind, value)
    if not record:
        raise Missing(f"the {kind} named {value} does not exist")
    return record["_id"]


def resolve(value):
    if isinstance(value, list):
        return [resolve(item) for item in value]
    if not isinstance(value, dict):
        return value
    if "$ref" in value:
        return find_id(value["$ref"]["kind"], value["$ref"]["name"])
    return {key: resolve(item) for key, item in value.items()}


def provision(kind, record):
    entry = kinds[kind]
    record = resolve(record)
    value = record[entry["identifier"]]
    readable = record.keys() - entry["writeOnly"]
    project, stored = find(kind, value, readable)
    if not stored:
        data = {key: item for key, item in record.items() if key not in entry["createOmit"]}
        post(kind, {"data": data}, project)
        _, stored = find(kind, value, readable)
    changes = {key: item for key, item in record.items() if stored.get(key) != item}
    if changes:
        post(f"{kind}/{stored['_id']}/update-item", {"data": changes}, project)


token = ""
login = {
    "email": {"_type": "Email", "value": os.environ["ONEUPTIME_ADMIN_EMAIL"]},
    "password": {"_type": "HashedString", "value": os.environ["ONEUPTIME_ADMIN_PASSWORD"]},
}
token = post("identity/login", {"data": login})["_miscData"]["accessToken"]

# A record waits for those it refers to, so go round until a round gets nowhere.
pending = [(kind, record) for kind, entry in kinds.items() for record in entry["records"]]
while pending:
    waiting, reasons = [], []
    for kind, record in pending:
        try:
            provision(kind, record)
        except Missing as reason:
            waiting.append((kind, record))
            reasons.append(f"provisioning: a {kind} is waiting, as {reason}")
    if len(waiting) == len(pending):
        sys.exit("\n".join(reasons))
    pending = waiting
