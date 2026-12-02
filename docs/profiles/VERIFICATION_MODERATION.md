# Connectly verification moderation

The verification feature is a request-and-review framework, not an automatic blue-check system. Users can submit a reason; requests are visible only to the requesting user through the client API. Approval must be performed by a trusted project administrator using the Supabase SQL editor or a future moderator-only server workflow. Never expose a service-role key to Flutter.

## Review queue (trusted administrator only)

```sql
select id, user_id, reason, status, created_at
from public.verification_requests
where status = 'pending'
order by created_at asc;
```

## Approve a request (trusted administrator only)

Replace the UUID placeholders with values from the review queue. Run the statements in one transaction after checking the account's authenticity and impersonation risk.

```sql
begin;
update public.verification_requests
set status = 'approved', reviewed_at = now(), updated_at = now()
where id = 'REQUEST_UUID' and status = 'pending';

update public.profiles
set is_verified = true, verified_at = now()
where id = 'USER_UUID';
commit;
```

## Reject a request (trusted administrator only)

```sql
update public.verification_requests
set status = 'rejected', reviewer_notes = 'Reason for rejection',
    reviewed_at = now(), updated_at = now()
where id = 'REQUEST_UUID' and status = 'pending';
```

The client cannot update request status or verified badge fields. A future moderator console must authenticate moderators on a trusted server and must not rely on user-editable profile metadata.
