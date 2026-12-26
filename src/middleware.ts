import type { NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/middleware";

export function middleware(request: NextRequest) {
  return updateSession(request);
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|assets/|models/|api/webhooks/|icons/|manifest.webmanifest|og.jpg|favicon.ico|.*\\.(?:png|jpg|jpeg|webp|svg)$).*)"],
};
