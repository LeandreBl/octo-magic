# The octopus mage's body from Argile Forge

Generated with the owner's own service, Argile Forge (https://argile-forge.fr):
a reference painting (GPT image, the prompt in `prompts.json`), then its
image-to-3d (`tools/argile.py model ref.png octo.glb --kind character --faces 10000`).
Textures shrunk by `tools/shrink_glb.py --size 1024`.

The model has no tentacles: game/mage3d.gd lays them along their physics
(game/tentacle.gd), paints them to match (game/octo.gdshader), splits the
model at the hat's brim so the hat can fall, and puts glowing eyeballs in
its sockets; the dye (look.hat) only turns its skin, never its clothes
(Mage3D.skin_mask tells them apart by shape: their paint is the same violet).
