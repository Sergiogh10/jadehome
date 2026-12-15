import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    // Los tests de integración comparten la base `jadehome_test`: un archivo cada vez.
    fileParallelism: false,
    globalSetup: ["./test/helpers/global-setup.ts"],
    testTimeout: 20000,
  },
});
