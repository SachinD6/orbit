import { execFileSync } from 'node:child_process';
import { expect } from 'e2e';
import { test } from './fixtures.ts';

type Screen = Parameters<Parameters<typeof test>[1]>[0]['screen'];
type App = Parameters<Parameters<typeof test>[1]>[0]['app'];
type Device = Parameters<Parameters<typeof test>[1]>[0]['device'];

// agent-device sends Android double-tap presses too slowly for a media seek
// window, so send both input taps close together.
async function fastDoubleTap(
  device: Device,
  xPercent: number,
  yPercent: number,
) {
  const viewport = await device.viewport();
  const x = Math.round((viewport.width * xPercent) / 100);
  const y = Math.round((viewport.height * yPercent) / 100);
  const serial = device.unstable_raw.deviceId;
  execFileSync('adb', [
    '-s',
    serial,
    'shell',
    `input tap ${x} ${y}; sleep 0.08; input tap ${x} ${y}`,
  ]);
}

async function createVault(screen: Screen) {
  const create = screen.getByRole('button', 'Create vault');
  await expect(create).toBeVisible({ timeout: 30_000 });
  await create.tap();
  await expect(screen.getByTestId('library-title')).toHaveText('Library');
}

async function importVideo(app: App, screen: Screen) {
  await app.clearState();
  await createVault(screen);
  await screen.getByRole('button', 'Import').tap();
  const sample = screen.getByText('sample.mp4', { exact: true });
  await expect(sample).toBeVisible({ timeout: 30_000 });
  await sample.tap();
  await expect(screen.getByText(/sample\.mp4/)).toBeVisible({ timeout: 60_000 });
}

async function openVideo(app: App, screen: Screen) {
  await importVideo(app, screen);
  await screen.getByText(/sample\.mp4/).tap();
  await expect(screen.getByText(/sample\.mp4/)).toBeVisible({ timeout: 30_000 });
}

async function ensureControls(screen: Screen) {
  const play = screen.getByTestId('media-play');
  if (!(await play.isVisible())) {
    await screen.tapAt({ x: '50%', y: '40%' });
  }
  await expect(play).toBeVisible();
}

async function controlRowGap(screen: Screen) {
  const playBox = await screen.getByTestId('media-play').boundingBox();
  const fitBox = await screen.getByTestId('media-fit').boundingBox();
  if (!playBox || !fitBox) throw new Error('video controls are hidden');
  return Math.abs(playBox.y - fitBox.y);
}

test('creates a vault, imports a video, and keeps it after relaunch', async ({
  app,
  screen,
}) => {
  await app.clearState();
  await createVault(screen);
  await expect(screen.getByText('Nothing here yet')).toBeVisible();
  await expect(screen.getByTestId('library-more')).toBeVisible();

  await screen.getByRole('button', 'Import').tap();
  const sample = screen.getByText('sample.mp4', { exact: true });
  await expect(sample).toBeVisible({ timeout: 30_000 });
  await sample.tap();
  await expect(screen.getByText(/sample\.mp4/)).toBeVisible({ timeout: 60_000 });
  await expect(screen.getByText(/Favorites/)).toBeHidden();

  await app.restart();
  await expect(screen.getByTestId('library-title')).toHaveText('Library');
  await expect(screen.getByText(/sample\.mp4/)).toBeVisible();
  await expect(screen.getByRole('button', 'Create vault')).toBeHidden();
});

test('video gestures, orientation, fullscreen, and back work end to end', async ({
  app,
  device,
  screen,
}) => {
  await openVideo(app, screen);
  await device.setOrientation('portrait');
  await ensureControls(screen);

  const play = screen.getByTestId('media-play');
  await expect(play).toHaveAccessibleName('Pause', { timeout: 10_000 });
  await play.tap();
  await expect(play).toHaveAccessibleName('Play');

  await fastDoubleTap(device, 20, 45);
  await expect(screen.getByText('-10s')).toBeVisible();
  await fastDoubleTap(device, 80, 45);
  await expect(screen.getByText('+10s')).toBeVisible();
  await expect(screen.getByText('0:10')).toBeVisible();

  await fastDoubleTap(device, 20, 45);
  await expect(screen.getByText('-10s')).toBeVisible();
  await expect(screen.getByText('0:00')).toBeVisible();

  await ensureControls(screen);
  await play.tap();
  await expect(play).toHaveAccessibleName('Pause');
  await expect(play).toBeHidden({ timeout: 8_000 });

  await fastDoubleTap(device, 20, 45);
  await expect(screen.getByText('-10s')).toBeVisible();
  await expect(play).toBeHidden();

  await screen.swipe({
    from: { x: '15%', y: '65%' },
    to: { x: '15%', y: '25%' },
    duration: 400,
  });
  await expect(screen.getByText(/Brightness \d+%/)).toBeVisible();

  await screen.swipe({
    from: { x: '85%', y: '35%' },
    to: { x: '85%', y: '60%' },
    duration: 400,
  });
  await expect(screen.getByText(/Volume \d+%/)).toBeVisible();
  await expect(play).toBeHidden();

  await ensureControls(screen);
  await expect(play).toHaveAccessibleName('Pause');
  await play.tap();
  await expect(play).toHaveAccessibleName('Play');
  await screen.getByTestId('media-orientation').tap();
  await screen.getByText('Landscape', { exact: true }).tap();
  await expect
    .poll(() => controlRowGap(screen), { timeout: 10_000 })
    .toBeLessThan(40);

  await screen.getByTestId('media-orientation').tap();
  await screen.getByText('Auto rotate', { exact: true }).tap();
  await expect
    .poll(() => controlRowGap(screen), { timeout: 10_000 })
    .toBeGreaterThan(60);

  await ensureControls(screen);
  await screen.getByTestId('media-fullscreen').tap();
  await expect(screen.getByTestId('media-fullscreen')).toHaveAccessibleName(
    'Exit fullscreen',
  );
  await device.back();
  await expect(screen.getByTestId('media-fullscreen')).toHaveAccessibleName(
    'Fullscreen',
  );
  await device.back();
  await expect(screen.getByTestId('library-title')).toHaveText('Library');
});

test('favorites live on a dedicated page and can be removed', async ({
  app,
  device,
  screen,
}) => {
  await importVideo(app, screen);
  await screen.getByText(/sample\.mp4/).longPress();
  await expect(screen.getByRole('button', 'Favorite')).toBeVisible();
  await screen.getByRole('button', 'Favorite').tap();
  await expect(screen.getByText('Added to favorites.')).toBeVisible({
    timeout: 15_000,
  });

  await screen.getByTestId('library-more').tap();
  await screen.getByText('Favorites', { exact: true }).tap();
  await expect(screen.getByText('Favorites', { exact: true })).toBeVisible();
  await expect(screen.getByText(/sample\.mp4/)).toBeVisible();
  await expect(screen.getByText('No favorites yet')).toBeHidden();

  await screen.getByLabel('Remove from favorites').tap();
  await expect(screen.getByText('No favorites yet')).toBeVisible();
  await expect(screen.getByText(/sample\.mp4/)).toBeHidden();

  await device.back();
  await expect(screen.getByTestId('library-title')).toHaveText('Library');
});
