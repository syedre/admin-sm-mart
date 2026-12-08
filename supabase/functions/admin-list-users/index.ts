import { createClient } from 'npm:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return Response.json({ error: 'Method not allowed' }, { status: 405, headers: corsHeaders });
  }

  const authorization = req.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) {
    return Response.json({ error: 'Unauthorized' }, { status: 401, headers: corsHeaders });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return Response.json({ error: 'Server configuration is incomplete' }, { status: 500, headers: corsHeaders });
  }

  const token = authorization.slice('Bearer '.length);
  const callerClient = createClient(supabaseUrl, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: callerData, error: callerError } = await callerClient.auth.getUser(token);

  if (callerError || !callerData.user) {
    return Response.json({ error: 'Unauthorized' }, { status: 401, headers: corsHeaders });
  }

  const allowedAdminEmail = (Deno.env.get('ADMIN_EMAIL') ?? 'admin@gmail.com').toLowerCase();
  if ((callerData.user.email ?? '').toLowerCase() !== allowedAdminEmail) {
    return Response.json({ error: 'Forbidden' }, { status: 403, headers: corsHeaders });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const users: Array<{ phone: string | null; created_at: string }> = [];
  const perPage = 1000;
  let page = 1;

  while (page <= 10) {
    const { data, error } = await adminClient.auth.admin.listUsers({ page, perPage });
    if (error) {
      console.error('Could not list Auth users:', error.message);
      return Response.json({ error: 'Could not retrieve authenticated users' }, { status: 500, headers: corsHeaders });
    }
    for (const user of data.users) {
      users.push({ phone: user.phone ?? null, created_at: user.created_at });
    }
    if (data.users.length < perPage) break;
    page += 1;
  }

  users.sort((a, b) => Date.parse(b.created_at) - Date.parse(a.created_at));
  return Response.json({ users, truncated: page > 10 }, {
    headers: { ...corsHeaders, 'Cache-Control': 'no-store' },
  });
});
