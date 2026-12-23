import { expect, test } from '@playwright/test';
import { SOURCE_REPOSITORY_URL, sourceCodeUrl } from '../../src/lib/source-code';

test('the source link opens the deployed revision when the build knows it, else the repository', () => {
  expect(sourceCodeUrl('1955b55ed91b4ef67004248e9b5bafc9017b817a')).toBe(`${SOURCE_REPOSITORY_URL}/tree/1955b55ed91b4ef67004248e9b5bafc9017b817a`);
  for (const bad of [undefined, '', 'main', '../x', 'zz12345']) expect(sourceCodeUrl(bad)).toBe(SOURCE_REPOSITORY_URL);
});
