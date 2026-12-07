import { describe, it, before, after, beforeEach } from "node:test";
import { readFileSync } from "node:fs";
import { resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import { doc, setDoc, updateDoc } from "firebase/firestore";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const PROJECT_ID = "heckle-golf-sim";

const firestoreRules = readFileSync(
  resolve(__dirname, "../../firestore.rules"),
  "utf8"
);

describe("Career Mode Firestore Security Rules (Section 6)", () => {
  let testEnv;

  before(async () => {
    const fsHostPort = (process.env.FIRESTORE_EMULATOR_HOST || "127.0.0.1:8080").split(":");
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        rules: firestoreRules,
        host: fsHostPort[0],
        port: parseInt(fsHostPort[1], 10),
      },
    });
  });

  after(async () => {
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  beforeEach(async () => {
    if (testEnv) {
      await testEnv.clearFirestore();
      await testEnv.withSecurityRulesDisabled(async (adminCtx) => {
        await setDoc(doc(adminCtx.firestore(), "system/status"), { paused: false });
      });
    }
  });

  it("allows host to create a valid career and blocks immutable seed mutation", async () => {
    const alice = testEnv.authenticatedContext("alice_uid");
    const dbA = alice.firestore();
    const careerRef = doc(dbA, "careers/C_7K9P2M_1764530000");

    await assertSucceeds(setDoc(careerRef, {
      schema_version: 1,
      career_id: "C_7K9P2M_1764530000",
      join_code: "7K9P2M",
      career_name: "Saturday Legends Tour",
      host_uid: "alice_uid",
      universe_seed_str: "6194028491038472915",
      status: "open",
      max_members: 16,
      member_count: 1,
    }));

    await assertFails(updateDoc(careerRef, { universe_seed_str: "999999999" }));
  });

  it("enforces member_count + 1 cap and isolates member writes by owner_uid", async () => {
    const alice = testEnv.authenticatedContext("alice_uid");
    const bob = testEnv.authenticatedContext("bob_uid");
    const careerPath = "careers/C_7K9P2M_1764530000";

    await assertSucceeds(setDoc(doc(alice.firestore(), careerPath), {
      schema_version: 1,
      career_id: "C_7K9P2M_1764530000",
      join_code: "7K9P2M",
      career_name: "Saturday Legends Tour",
      host_uid: "alice_uid",
      universe_seed_str: "6194028491038472915",
      status: "open",
      max_members: 2,
      member_count: 1,
    }));

    await assertSucceeds(updateDoc(doc(bob.firestore(), careerPath), { member_count: 2 }));
    await assertFails(updateDoc(doc(bob.firestore(), careerPath), { member_count: 3 }));

    await assertSucceeds(setDoc(doc(alice.firestore(), `${careerPath}/members/alice_uid__prof1`), {
      schema_version: 1,
      owner_uid: "alice_uid",
      player_name: "Mike",
      current_league: "amateur",
    }));

    await assertFails(setDoc(doc(bob.firestore(), `${careerPath}/members/alice_uid__prof1`), {
      schema_version: 1,
      owner_uid: "bob_uid",
      player_name: "Bob Hijack",
      current_league: "amateur",
    }));
  });

  it("rejects all career writes when system/status.paused is true", async () => {
    await testEnv.withSecurityRulesDisabled(async (adminCtx) => {
      await setDoc(doc(adminCtx.firestore(), "system/status"), { paused: true });
    });
    const alice = testEnv.authenticatedContext("alice_uid");
    await assertFails(setDoc(doc(alice.firestore(), "careers/C_PAUSED_1"), {
      schema_version: 1,
      career_id: "C_PAUSED_1",
      join_code: "7K9P2M",
      career_name: "Paused Tour",
      host_uid: "alice_uid",
      universe_seed_str: "123456",
      status: "open",
      max_members: 8,
      member_count: 1,
    }));
  });
});
