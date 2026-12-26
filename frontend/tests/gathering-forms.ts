import { expect, type Locator, type Page } from '@playwright/test';
import { inNewLook } from './refined';

/**
 * Filling in the event and space forms in both designs. Today's design shows three steps with
 * "Continue"; the refined one shows a sheet whose rows and round buttons open a page each. The
 * fields, their names and what is saved are the same.
 */
type EventPart = 'main' | 'when' | 'where' | 'link' | 'tags' | 'signup' | 'audience' | 'invite';
const STEP: Record<EventPart, number> = { main: 0, when: 0, where: 1, link: 1, tags: 1, signup: 2, audience: 2, invite: 2 };

export async function eventForm(page: Page, name: 'Create event' | 'Edit event' = 'Create event') {
  const form = page.getByRole('form', { name });
  await expect(form).toBeVisible();
  const refined = await inNewLook(page);
  const root = refined ? page.getByRole('dialog').filter({ has: page.locator('form.form-sheet-page') }).filter({ hasNot: page.getByLabel('Space name') }) : form;
  /** Show the part of the form with these fields. */
  async function to(part: EventPart) {
    if (!refined) {
      const steps = form.getByRole('progressbar');
      if (!(await steps.count())) return; // Editing and sharing show everything at once.
      for (let now = Number(await steps.getAttribute('value')) - 1; now > STEP[part]; now--) {
        await form.getByRole('button', { name: 'Back', exact: true }).click();
        await expect(steps).toHaveAttribute('value', String(now));
      }
      for (let now = Number(await steps.getAttribute('value')) - 1; now < STEP[part]; now++) {
        await form.getByRole('button', { name: 'Continue', exact: true }).click();
        await expect(steps).toHaveAttribute('value', String(now + 2));
      }
      return;
    }
    if (!(await form.isVisible())) await root.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(form).toBeVisible();
    if (part === 'main' || part === 'audience') return;
    await (part === 'when' ? form.getByRole('button', { name: /^Date:/ })
      : part === 'where' ? form.locator(':scope > .sheet-row')
      : form.getByRole('button', { name: part === 'link' ? 'Ticket and link' : part === 'tags' ? /^Tags/ : part === 'signup' ? 'Sign-up' : /^Invite/ })).click();
    await expect(form).toBeHidden();
  }
  /** Days as YYYY-MM-DD, times as HH:MM. */
  async function setWhen({ start, end, from, until }: { start?: string; end?: string; from?: string; until?: string }) {
    await to('when');
    if (start) {
      if (!refined) {
        await root.getByLabel('Start date').fill(start);
        await root.getByLabel('End date').fill(end ?? start);
      } else {
        await pickDay(root, start);
        if (end && end !== start) {
          await root.getByRole('switch', { name: 'Several days' }).check();
          await pickDay(root, end);
        }
      }
    }
    if (from) await root.getByLabel('Start time').fill(from);
    if (until) await root.getByLabel('End time').fill(until);
  }
  async function chooseSpace(query: string, title: RegExp) {
    await to('where');
    if (!refined) await root.getByLabel('Space', { exact: true }).fill(query);
    else await root.getByRole('searchbox', { name: 'Search spaces by name or address' }).fill(query);
    await root.getByRole('button', { name: title }).first().click();
    await expectSpace(title);
  }
  /** The space the event happens at. */
  async function expectSpace(title: RegExp | string) {
    if (!refined) return expect(form.getByRole('group', { name: 'Chosen space' })).toContainText(title);
    await to('main');
    await expect(form.locator(':scope > .sheet-row')).toContainText(title);
  }
  async function goOnline() {
    await to('where');
    if (refined) await root.getByRole('button', { name: 'Online', exact: true }).click();
    else await root.getByRole('radio', { name: 'Online', exact: true }).check();
  }
  /** On an external platform, with this link. */
  async function linkTo(url: string) {
    await to('link');
    await root.getByLabel('This event is on an external platform').check();
    await root.getByLabel('Link to the event page').fill(url);
  }
  /** Invite one of the people you know, the nth of the list; again takes them out. */
  async function invite(nth = 0) {
    await to('invite');
    const people = root.getByRole('group', { name: 'Invite', exact: true });
    if (refined) return people.getByRole('button').nth(nth).click();
    const invited = root.getByRole('radio', { name: /^Only people I invite/ });
    if (!(await invited.isChecked())) await invited.check();
    await people.getByRole('checkbox').nth(nth).click();
  }
  const similar = root.getByRole('region', { name: 'Is it one of these?' });
  /**
   * Press the form's main button. An event for everyone is compared with existing ones first; other
   * tests' events can match on the same server, so by default it is published anyway.
   */
  async function submit({ anyway = true } = {}) {
    await to(refined ? 'main' : 'audience');
    await root.getByRole('button', { name: name === 'Create event' ? 'Create event' : 'Save changes', exact: true }).click();
    if (!anyway || name === 'Edit event') return;
    await expect(similar.or(root.getByRole('alert')).or(page.locator('html:not(:has([data-component="EventComposer"]))')).first()).toBeAttached({ timeout: 15_000 });
    if (await similar.count()) await similar.getByRole('button', { name: 'None of these, create mine' }).click();
  }
  return { form, root, refined, to, setWhen, chooseSpace, expectSpace, goOnline, linkTo, invite, submit, similar };
}

async function pickDay(root: Locator, date: string) {
  const day = new Date(`${date}T12:00`);
  const month = day.toLocaleDateString('en-US', { month: 'long', ...(day.getFullYear() === new Date().getFullYear() ? {} : { year: 'numeric' }) });
  const calendar = root.locator('.month-calendar');
  for (let i = 0; i < 24 && (await calendar.getAttribute('aria-label')) !== month; i++) {
    const [year, shown] = (await calendar.locator('[aria-live]').innerText()).split(' ').reverse();
    const at = new Date(`${shown ?? year} 1, ${shown ? year : new Date().getFullYear()}`);
    await calendar.getByRole('button', { name: at < day ? 'Next month' : 'Previous month' }).click();
  }
  await calendar.getByRole('button', { name: day.toLocaleDateString('en-US', { weekday: 'long', day: 'numeric', month: 'long' }), exact: true }).click();
}

/** The open space form; `Add space` is called `New space` in the refined design. */
export async function spaceForm(page: Page, name: 'Add space' | 'Edit space' = 'Add space') {
  const refined = await inNewLook(page);
  const root = page.getByRole('dialog', { name: refined && name === 'Add space' ? 'New space' : name });
  const form = root.locator('form');
  /** The refined sheet keeps the address and the tags on their own pages. */
  async function to(part: 'main' | 'address' | 'tags') {
    if (!refined) return;
    // The dialog's name changes with its page.
    const sheet = page.getByRole('dialog').filter({ has: page.getByLabel('Space name', { exact: true }) });
    if (!(await sheet.locator('form').isVisible())) await sheet.getByRole('button', { name: 'Save', exact: true }).click();
    await expect(sheet.locator('form')).toBeVisible();
    if (part === 'address') await sheet.locator('form > .sheet-row').click();
    if (part === 'tags') await sheet.getByRole('button', { name: /^Tags/ }).click();
  }
  const sheet = refined ? page.getByRole('dialog').filter({ has: page.getByLabel('Space name', { exact: true }) }) : root;
  async function submit() {
    await to('main');
    await sheet.getByRole('button', { name: name === 'Edit space' ? 'Save changes' : refined ? 'Create' : 'Add space', exact: true }).click();
  }
  return { root: sheet, form, refined, to, submit };
}
