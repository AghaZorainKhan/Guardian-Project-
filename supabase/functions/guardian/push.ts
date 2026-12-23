import { importPKCS8, SignJWT } from "npm:jose@6.1.3";
export async function push(devices: { device: string; alert: string }[]) {
  const secret = Deno.env.get("GUARDIAN_FCM_JSON");
  if (!secret) return 0;
  const account = JSON.parse(secret);
  const key = await importPKCS8(account.private_key, "RS256");
  const endpoint = "https://oauth2.googleapis.com/token";
  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/firebase.messaging",
  })
    .setProtectedHeader({ alg: "RS256" }).setIssuedAt().setExpirationTime("30m")
    .setAudience(endpoint).setIssuer(account.client_email).sign(key);
  const access = await fetch(endpoint, {
    method: "POST",
    signal: AbortSignal.timeout(3000),
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!access.ok) return 0;
  const { access_token } = await access.json();
  const results = await Promise.allSettled(
    devices.map(async ({ device, alert }) => {
      const response = await fetch(
        "https://fcm.googleapis.com/v1/projects/" + account.project_id +
          "/messages:send",
        {
          method: "POST",
          signal: AbortSignal.timeout(4000),
          headers: {
            Authorization: "Bearer " + access_token,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: device,
              notification: {
                title: "Guardian • SOS",
                body: "Open Guardian to check your inbox.",
              },
              data: { type: "sos", alert },
              android: { priority: "high", ttl: "300s" },
              apns: {
                headers: {
                  "apns-expiration": String(
                    Math.floor(Date.now() / 1000) + 300,
                  ),
                },
              },
            },
          }),
        },
      );
      return response.ok;
    }),
  );
  return results.filter((r) => r.status === "fulfilled" && r.value).length;
}
