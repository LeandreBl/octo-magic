import { ExecutionContext, ForbiddenException, Injectable } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import type { AuthUser } from "./current-user.decorator";
import { FirebaseAuthGuard } from "./firebase-auth.guard";
import { FirebaseService } from "./firebase.service";

/**
 * The login, then an admin: a verified email listed in ADMIN_EMAILS. Verified,
 * or anyone could sign up with an admin's address before them.
 */
@Injectable()
export class AdminGuard extends FirebaseAuthGuard {
  private readonly emails: string[];

  constructor(firebase: FirebaseService, config: ConfigService) {
    super(firebase);
    this.emails = (config.get<string>("ADMIN_EMAILS") ?? "")
      .toLowerCase().split(",").map((e) => e.trim()).filter(Boolean);
  }

  async canActivate(context: ExecutionContext): Promise<boolean> {
    await super.canActivate(context);
    const user: AuthUser = context.switchToHttp().getRequest().user;
    if (!user.emailVerified || !this.emails.includes(String(user.email).toLowerCase())) {
      throw new ForbiddenException("not an admin");
    }
    return true;
  }
}
