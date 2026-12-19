import { test as base } from '@e2e-dev/mobile';

export const test = base.extend({
  device: [
    async ({ device }, use) => {
      await device.installApp();
      await use(device);
    },
    { scope: 'worker' },
  ],
});
