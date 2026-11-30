import {
  Body,
  Controller,
  Delete,
  Get,
  NotFoundException,
  Param,
  Patch,
  Put,
  Query,
  StreamableFile,
  UseGuards,
} from "@nestjs/common";
import { ApiBearerAuth, ApiBody, ApiOperation, ApiProduces, ApiTags } from "@nestjs/swagger";
import { Prisma } from "@prisma/client";
import { AdminGuard } from "../auth/admin.guard";
import { AuthUser, CurrentUser } from "../auth/current-user.decorator";
import { LobbyService } from "../lobby/lobby.service";
import { characterName, jsonObject, spellId } from "../player/player.controller";
import { PlayerService } from "../player/player.service";
import { PrismaService } from "../prisma/prisma.service";

const DAY = 24 * 3600 * 1000;
const MAX_PAGE = 100;

/** The admin panel's API (admin/): every account, its characters and spells, the lobby. */
@ApiTags("admin")
@ApiBearerAuth()
@UseGuards(AdminGuard)
@Controller("admin")
export class AdminController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly players: PlayerService,
    private readonly lobby: LobbyService,
  ) {}

  @Get("me")
  @ApiOperation({ summary: "The admin logged in: {email}, 403 for anyone else" })
  me(@CurrentUser() user: AuthUser) {
    return { email: user.email };
  }

  @Get("stats")
  @ApiOperation({ summary: "Counts: accounts, active ones, characters, spells, the live lobby" })
  async stats() {
    const since = (days: number) => ({ where: { lastSeen: { gte: new Date(Date.now() - days * DAY) } } });
    const [accounts, active1, active7, active30, characters, spells] = await Promise.all([
      this.prisma.account.count(),
      this.prisma.account.count(since(1)),
      this.prisma.account.count(since(7)),
      this.prisma.account.count(since(30)),
      this.prisma.character.count(),
      this.prisma.spell.count(),
    ]);
    const rooms = this.lobby.list();
    return {
      accounts, active: { day: active1, week: active7, month: active30 }, characters, spells,
      lobby: { rooms: rooms.length, players: rooms.reduce((n, r) => n + r.players, 0) },
    };
  }

  @Get("players")
  @ApiOperation({ summary: "Accounts, last seen first: {items, total}; q searches the email, uid and character names" })
  async listPlayers(@Query("q") q = "", @Query("offset") offset = "0", @Query("limit") limit = "50") {
    q = q.trim();
    let where: Prisma.AccountWhereInput = {};
    if (q) {
      const named = await this.prisma.character.findMany({
        where: { name: { contains: q, mode: "insensitive" } }, select: { uid: true },
      });
      where = { OR: [
        { email: { contains: q, mode: "insensitive" } },
        { uid: { contains: q } },
        { uid: { in: named.map((c) => c.uid) } },
      ] };
    }
    const [accounts, total] = await Promise.all([
      this.prisma.account.findMany({
        where, orderBy: { lastSeen: "desc" },
        skip: Math.max(0, Number(offset) || 0), take: Math.min(MAX_PAGE, Math.max(1, Number(limit) || 50)),
      }),
      this.prisma.account.count({ where }),
    ]);
    const uids = { uid: { in: accounts.map((a) => a.uid) } };
    const [characters, spells] = await Promise.all([
      this.prisma.character.groupBy({ by: ["uid"], where: uids, _count: { _all: true } }),
      this.prisma.spell.groupBy({ by: ["uid"], where: uids, _count: { _all: true } }),
    ]);
    const count = (rows: { uid: string; _count: { _all: number } }[], uid: string) =>
      rows.find((r) => r.uid === uid)?._count._all ?? 0;
    return {
      items: accounts.map((a) => ({ ...a, characters: count(characters, a.uid), spells: count(spells, a.uid) })),
      total,
    };
  }

  @Get("players/:uid")
  @ApiOperation({ summary: "An account with its characters (and their profiles) and spells" })
  async player(@Param("uid") uid: string) {
    const [account, characters, spells] = await Promise.all([
      this.prisma.account.findUnique({ where: { uid } }),
      this.prisma.character.findMany({ where: { uid }, orderBy: { createdAt: "asc" } }),
      this.prisma.spell.findMany({ where: { uid }, select: { id: true, updatedAt: true }, orderBy: { updatedAt: "desc" } }),
    ]);
    if (!account && !characters.length && !spells.length) throw new NotFoundException("no such player");
    return { account: account ?? { uid, email: null, createdAt: null, lastSeen: null }, characters, spells };
  }

  @Delete("players/:uid")
  @ApiOperation({ summary: "Erase an account's characters and spells (its Firebase login stays)" })
  async deletePlayer(@Param("uid") uid: string) {
    await this.players.deleteAll(uid);
    return { ok: true };
  }

  @Patch("characters/:id")
  @ApiOperation({ summary: "Rename a character: {name}" })
  @ApiBody({ schema: { type: "object" } })
  async renameCharacter(@Param("id") id: string, @Body() body: unknown) {
    await this.players.renameCharacter(await this.owner(id), id, characterName(jsonObject(body, "body").name));
    return { ok: true };
  }

  @Put("characters/:id/profile")
  @ApiOperation({ summary: "Overwrite a character's profile (game/profile.gd, Profile.to_dict())" })
  @ApiBody({ schema: { type: "object" } })
  async putProfile(@Param("id") id: string, @Body() profile: unknown) {
    await this.players.putProfile(await this.owner(id), id, jsonObject(profile, "profile"));
    return { ok: true };
  }

  @Delete("characters/:id")
  @ApiOperation({ summary: "Delete a character and its profile" })
  async deleteCharacter(@Param("id") id: string) {
    await this.players.deleteCharacter(await this.owner(id), id);
    return { ok: true };
  }

  @Get("players/:uid/spells/:id")
  @ApiOperation({ summary: "A player's .spell bundle (zip)" })
  @ApiProduces("application/zip")
  async getSpell(@Param("uid") uid: string, @Param("id") id: string) {
    const bundle = await this.players.getSpell(uid, spellId(id));
    if (!bundle) throw new NotFoundException("no such spell");
    return new StreamableFile(bundle, { type: "application/zip", disposition: `attachment; filename="${id}.spell"` });
  }

  @Delete("players/:uid/spells/:id")
  @ApiOperation({ summary: "Delete a player's spell" })
  async deleteSpell(@Param("uid") uid: string, @Param("id") id: string) {
    const { count } = await this.prisma.spell.deleteMany({ where: { uid, id: spellId(id) } });
    if (!count) throw new NotFoundException("no such spell");
    return { ok: true };
  }

  @Get("lobby")
  @ApiOperation({ summary: "The coop rooms open right now: [{code, players}]" })
  rooms() {
    return this.lobby.list();
  }

  private async owner(id: string): Promise<string> {
    const c = await this.prisma.character.findUnique({ where: { id }, select: { uid: true } });
    if (!c) throw new NotFoundException("no such character");
    return c.uid;
  }
}
