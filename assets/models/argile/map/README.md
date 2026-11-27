# The graveyard's props (Argile Forge)

Made with the owner's Argile Forge (https://argile-forge.fr), with
`tools/argile.py`: for each model, `image "<prompt>" dir --for-3d --count 3`,
the best image picked by eye (or a GPT image made with the Codex CLI where
`prompts.json` says so), then `model dir/<n>.png out.glb --faces <n>`;
then `tools/glb_shrink.py out.glb <name>.glb` (512 px JPEG texture, matte).
The prompts and face counts are in `prompts.json`. Placed by `game/map3d.gd`.
