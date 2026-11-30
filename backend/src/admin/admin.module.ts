import { Module } from "@nestjs/common";
import { LobbyModule } from "../lobby/lobby.module";
import { PlayerModule } from "../player/player.module";
import { AdminController } from "./admin.controller";
import { MetricsService } from "./metrics.service";

@Module({ imports: [PlayerModule, LobbyModule], controllers: [AdminController], providers: [MetricsService] })
export class AdminModule {}
