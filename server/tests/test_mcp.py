import json

from conftest import FIXTURES


def rpc(client, headers, method, params=None):
    r = client.post(
        "/mcp/",
        json={"jsonrpc": "2.0", "id": 1, "method": method, "params": params or {}},
        headers={**headers, "Accept": "application/json, text/event-stream"},
    )
    assert r.status_code == 200, r.text
    return r.json()["result"]


def call(client, headers, name, **args):
    return rpc(client, headers, "tools/call", {"name": name, "arguments": args})


def content(result):
    return json.loads(result["content"][0]["text"])


def test_mcp_needs_a_token(client):
    assert client.post("/mcp/", json={}).status_code == 401


def test_initialize_and_tools(client, agent):
    hello = rpc(
        client,
        agent,
        "initialize",
        {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}},
    )
    assert hello["serverInfo"]["name"] == "appdrop"
    names = {t["name"] for t in rpc(client, agent, "tools/list")["tools"]}
    assert names == {"deploy_apk", "get_deploy_status", "list_deploys"}


def test_deploy_through_mcp(client, phone, agent):
    command = content(call(client, agent, "deploy_apk", note="Fix login"))["command"]
    path = command.split("https://drop.test")[1]
    apk = (FIXTURES / "demo-v1.apk").read_bytes()
    uploaded = client.post(path, files={"apk": apk})
    assert uploaded.status_code == 201, uploaded.text
    assert client.post(path, files={"apk": apk}).status_code == 410

    rid = uploaded.json()["id"]
    assert content(call(client, agent, "get_deploy_status", release_id=rid, wait_seconds=0))["status"] == "pending"
    client.post(f"/api/device/releases/{rid}/status", json={"status": "installed"}, headers=phone)
    assert content(call(client, agent, "get_deploy_status", release_id=rid))["status"] == "installed"
    listed = call(client, agent, "list_deploys", package_name="com.example.demo")
    assert content(listed)["version_code"] == 1

    missing = call(client, agent, "get_deploy_status", release_id=999, wait_seconds=0)
    assert missing["isError"] and "not found" in missing["content"][0]["text"]


def test_upload_link_stays_on_the_address_the_agent_uses(client, phone, agent):
    def link(host):
        return content(call(client, {**agent, "Host": host}, "deploy_apk"))["command"].split()[-1]

    assert link("old.test").startswith("https://old.test/api/upload/")
    assert link("evil.test").startswith("https://drop.test/api/upload/")
