import { Global, Module } from "@nestjs/common";
import { AdminGuard } from "./admin.guard";
import { FirebaseAuthGuard } from "./firebase-auth.guard";
import { FirebaseService } from "./firebase.service";

@Global()
@Module({
  providers: [FirebaseService, FirebaseAuthGuard, AdminGuard],
  exports: [FirebaseService, FirebaseAuthGuard, AdminGuard],
})
export class AuthModule {}
