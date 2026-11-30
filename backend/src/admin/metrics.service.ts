import { Injectable, Logger, OnApplicationBootstrap, OnApplicationShutdown } from "@nestjs/common";
import { LobbyService } from "../lobby/lobby.service";
import { PrismaService } from "../prisma/prisma.service";

const DAY = 24 * 3600 * 1000;
const EVERY = 10 * 60 * 1000;

/** A chart's span and the bucket its samples are averaged over (Postgres date_trunc). */
export const RANGES = {
  day: { span: DAY, bucket: "minute" },
  week: { span: 7 * DAY, bucket: "hour" },
  month: { span: 30 * DAY, bucket: "day" },
  year: { span: 365 * DAY, bucket: "day" },
} as const;
export type Range = keyof typeof RANGES;

/**
 * The admin metrics: counted now for the dashboard, and sampled every 10
 * minutes into metric_samples for its charts.
 * ponytail: samples are kept forever (~50k rows a metric a year); prune if it grows.
 */
@Injectable()
export class MetricsService implements OnApplicationBootstrap, OnApplicationShutdown {
  private readonly logger = new Logger(MetricsService.name);
  private timer?: NodeJS.Timeout;

  constructor(
    private readonly prisma: PrismaService,
    private readonly lobby: LobbyService,
  ) {}

  onApplicationBootstrap() {
    void this.sample();
    this.timer = setInterval(() => void this.sample(), EVERY);
    this.timer.unref();
  }

  onApplicationShutdown() {
    clearInterval(this.timer);
  }

  /** Every metric's value now, by name. */
  async current(): Promise<Record<string, number>> {
    const active = (days: number) =>
      this.prisma.account.count({ where: { lastSeen: { gte: new Date(Date.now() - days * DAY) } } });
    const [accounts, activeDay, activeWeek, activeMonth, characters, spells] = await Promise.all([
      this.prisma.account.count(), active(1), active(7), active(30),
      this.prisma.character.count(), this.prisma.spell.count(),
    ]);
    const rooms = this.lobby.list();
    return {
      accounts, activeDay, activeWeek, activeMonth, characters, spells,
      coopRooms: rooms.length, coopPlayers: rooms.reduce((n, r) => n + r.players, 0),
    };
  }

  async sample() {
    try {
      const values = await this.current();
      await this.prisma.metricSample.createMany({
        data: Object.entries(values).map(([metric, value]) => ({ metric, value })),
      });
    } catch (err) {
      this.logger.warn(`metrics not sampled: ${err}`);
    }
  }

  /** Each metric's samples over the range, averaged by bucket: {metric: [{at, value}]}. */
  async history(range: Range) {
    const { span, bucket } = RANGES[range];
    const rows = await this.prisma.$queryRaw<{ metric: string; at: Date; value: number }[]>`
      SELECT "metric", date_trunc(${bucket}, "at") AS "at", avg("value")::float8 AS "value"
      FROM "metric_samples" WHERE "at" >= ${new Date(Date.now() - span)}
      GROUP BY 1, 2 ORDER BY 2`;
    const out: Record<string, { at: Date; value: number }[]> = {};
    for (const { metric, at, value } of rows) (out[metric] ??= []).push({ at, value });
    return out;
  }
}
