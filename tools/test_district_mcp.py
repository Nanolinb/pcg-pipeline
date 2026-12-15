# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp==1.30.0"]
# ///
"""End-to-end stdio smoke test with a temporary HOME, never the artist's draft."""
import asyncio
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


async def main():
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, HOME=tmp, XDG_DATA_HOME=tmp, XDG_CACHE_HOME=tmp)
        config = StdioServerParameters(command=sys.executable, env=env,
                                       args=[str(Path(__file__).with_name("district_mcp.py"))])
        async with stdio_client(config) as streams, ClientSession(*streams) as session:
            await session.initialize()
            assert len((await session.list_tools()).tools) == 5

            async def native(name, **kwargs):
                reply = await session.call_tool("building_" + name, kwargs)
                assert not reply.isError, reply.content
                return reply.structuredContent or json.loads(reply.content[0].text)

            assert (await native("inspect"))["error"]
            godot = env.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")
            subprocess.run([godot, "--headless", "--path", str(Path(__file__).resolve().parents[1]),
                            "-s", "scripts/tests/run_plan_integration.gd", "--", "--fixture"],
                           env=dict(env, PCG_TEST_HOME=tmp), check=True)
            scene = await native("inspect")
            assert scene["error"] == "" and scene["forecast"]
            sample = scene["plan"]["footprints"][0]["id"]
            options = dict(base=scene["base"], sample=sample, kind="arc", length=96,
                           width=10, bend=36, spacing=3, setback=4)
            preview = await native("layout", **options)
            assert preview["error"] == "" and len(preview["plan"]["footprints"]) > 8
            assert (await native("layout", **dict(options, width=0), propose=True))["error"]
            assert not list(Path(tmp).rglob("building-layout-proposal.json"))
            assert (await native("layout", **options, propose=True))["awaiting_human"]
            assert (await native("inspect"))["base"] == scene["base"]
            assert len(list(Path(tmp).rglob("building-layout-proposal.json"))) == 1

            async def run(name, **kwargs):
                reply = await session.call_tool("district_" + name, kwargs)
                assert not reply.isError, reply.content
                return reply.structuredContent or json.loads(reply.content[0].text)

            current = await run("inspect")
            assert current["error"] == "" and not current["saved"]
            assert (await run("preview", base=current["base"], commands=[dict(op="style", style="boho")]))["error"]
            args = dict(base=current["base"], commands=[dict(op="grow", seed=444)])
            preview = await run("preview", **args)
            assert len(preview["changes"]) == 8 and not preview["awaiting_human"]
            assert not list(Path(tmp).rglob("district_proposal.json"))
            plan = await run("preview", base=current["base"], commands=[
                dict(op="road", kind="arc", length=88, width=8, bend=40),
                dict(op="layer", field="bridge", value=True),
                dict(op="interior", id="A2", spec=dict(use="office", stairs=[], halls=[[2000,4000,7000,4000]]))])
            assert plan["error"] == "" and plan["network"]["paths"][1]["id"] == "bridge"
            assert plan["state"]["lots"]["A2"]["interior"]["use"] == "office"
            invalid = await run("propose", base=current["base"], commands=[dict(op="lock", id="A1", locked=False)])
            assert invalid["error"]
            assert (await run("propose", base="stale", commands=args["commands"]))["error"]
            assert not list(Path(tmp).rglob("district_proposal.json"))
            assert (await run("propose", **args))["awaiting_human"]
            files = list(Path(tmp).rglob("district_proposal.json"))
            assert len(files) == 1 and json.loads(files[0].read_text()) == args
            assert (await run("inspect"))["state"] == current["state"]
            print("DISTRICT_MCP: PASS")


if __name__ == "__main__":
    asyncio.run(main())
