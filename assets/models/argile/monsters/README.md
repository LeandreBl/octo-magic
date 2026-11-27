# Monsters from Argile Forge

Generated with the owner's own service, Argile Forge (https://argile-forge.fr):
a reference image (GPT image), then its image-to-3d (`tools/argile.py model`).
`prompts.json` holds each one's prompt, face count, texture size and the
joints its skeleton was fitted to, to regenerate them.

- Humanoids (imp, zombie, rotting_zombie, archfiend and the bosses lich,
  bone_herald, pyre_lord) are rigged on the KayKit
  medium skeleton by `tools/rig_monster.py` (Blender, automatic weights; the
  archfiend's wings on two extra bones the game flaps) and move with the
  KayKit animation library (`assets/models/kaykit/anims_medium.res`). The
  forge's own rig task failed on every try (Nov 2026).
- grave_maw and wraith are unrigged: the game moves their whole body.
- Textures are shrunk by `tools/shrink_glb.py` (JPEG files beside the GLB).
