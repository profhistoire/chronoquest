import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function jsonResponse(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse(405, { success: false, error: "Méthode non autorisée." });
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return jsonResponse(401, { success: false, error: "Connexion administrateur requise." });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !supabaseAnonKey || !serviceRoleKey) {
    return jsonResponse(500, { success: false, error: "Configuration serveur incomplète." });
  }

  const administrateurClient = createClient(supabaseUrl, supabaseAnonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: session, error: sessionError } =
    await administrateurClient.auth.getUser(authorization.slice("Bearer ".length));
  if (sessionError || !session.user) {
    return jsonResponse(401, { success: false, error: "Session invalide ou expirée." });
  }

  const { data: isAdmin, error: permissionError } =
    await administrateurClient.rpc("is_hub_admin");
  if (permissionError) {
    console.error("Hub admin authorization check failed.");
    return jsonResponse(500, { success: false, error: "Vérification des droits administrateur impossible." });
  }
  if (isAdmin !== true) {
    return jsonResponse(403, { success: false, error: "Action réservée à l’administratrice ChronoQuest." });
  }

  if (Number(request.headers.get("Content-Length") || 0) > 8192) {
    return jsonResponse(413, { success: false, error: "Requête trop volumineuse." });
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return jsonResponse(400, { success: false, error: "Requête JSON invalide." });
  }
  if (!body || typeof body !== "object" || Array.isArray(body)) {
    return jsonResponse(400, { success: false, error: "Données du collègue invalides." });
  }

  const data = body as Record<string, unknown>;
  const name = typeof data.name === "string" ? data.name.trim() : "";
  const email = typeof data.email === "string" ? data.email.trim().toLowerCase() : "";
  const password = typeof data.password === "string" ? data.password : "";
  const allowedSubjects = ["histoire", "geographie", "sciences_economiques"];
  const subjects = Array.isArray(data.subjects)
    ? [...new Set(data.subjects.filter(
      (subject): subject is string =>
        typeof subject === "string" && allowedSubjects.includes(subject),
    ))]
    : [];

  if (!name || name.length > 120) {
    return jsonResponse(400, { success: false, error: "Le nom du collègue est obligatoire (120 caractères maximum)." });
  }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return jsonResponse(400, { success: false, error: "Identifiant e-mail invalide." });
  }
  if (password.length < 12 || password.length > 128) {
    return jsonResponse(400, { success: false, error: "Le mot de passe doit contenir entre 12 et 128 caractères." });
  }
  if (!Array.isArray(data.subjects) ||
      subjects.length === 0 ||
      subjects.length !== data.subjects.length) {
    return jsonResponse(400, { success: false, error: "Sélectionne au moins une matière valide." });
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: createdUser, error: createError } =
    await supabaseAdmin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { full_name: name },
    });
  if (createError || !createdUser.user) {
    return jsonResponse(createError?.status === 422 ? 409 : 400, {
      success: false,
      error: createError?.message || "Création du compte impossible.",
    });
  }

  const { error: accessError } = await supabaseAdmin
    .from("hub_teacher_access")
    .insert({ email, display_name: name, subjects, is_admin: false });
  if (accessError) {
    const { error: rollbackError } =
      await supabaseAdmin.auth.admin.deleteUser(createdUser.user.id);
    if (rollbackError) {
      console.error("Teacher account cleanup failed after access insert failure.");
      return jsonResponse(500, {
        success: false,
        error: "Le compte Auth existe, mais son profil d’accès n’a pas été enregistré. Fais vérifier ce compte par l’administratrice.",
      });
    }
    console.error("Teacher access profile creation failed.");
    return jsonResponse(500, {
      success: false,
      error: "La création a été annulée car les droits d’accès n’ont pas pu être enregistrés. Tu peux réessayer.",
    });
  }

  return jsonResponse(200, { success: true, email });
});
