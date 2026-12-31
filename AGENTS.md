# Dream Force — Agent Working Guide

- Preserve Clean Architecture across presentation, application, domain, and infrastructure layers.
- Keep Next.js Route Handlers thin.
- Use append-only migrations in `apps/api/db/migrations`. Never alter an applied migration or manually change production schema.
- Keep secrets in local untracked environment files and Vercel environment settings.
- Run `npm run typecheck`, `npm run build`, and relevant tests after backend changes. Run Flutter analysis and tests for mobile changes.
- Session phases and completion follow the persisted schedule. Do not add Skip phase or Finish now actions.
