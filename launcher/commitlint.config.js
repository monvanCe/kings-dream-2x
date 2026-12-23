export default {
  extends: ['@commitlint/config-conventional'],
  rules: {
    'type-enum': [
      2,
      'always',
      ['feat', 'fix', 'perf', 'refactor', 'docs', 'chore', 'ci', 'style', 'test', 'revert'],
    ],
    // Tek paketli repo: scope serbest ama sabit bir liste ile sınırlı.
    'scope-enum': [
      2,
      'always',
      [
        'launcher',
        'ui',
        'api',
        'service',
        'assets',
        'cdn',
        'docker',
        'release',
        'deps',
        'ci',
        'infra',
        'build',
        'repo',
      ],
    ],
    'scope-empty': [0],
    'subject-case': [0],
    'header-max-length': [2, 'always', 100],
    'body-max-line-length': [0],
    'footer-max-line-length': [0],
  },
};
