# frozen_string_literal: true

require_relative 'spec_helper'

module Danger
  module SecretsCheckerSpecFixtures
    # Assembled at runtime so the repo itself never contains a string a secret scanner would flag.
    FAKE_SECRETS = {
      'AWS access key ID' => %w[AKIA IOSFODNN7EXAMPLE].join,
      'GitHub token' => ['ghp_', 'a1B2c3D4e5F6g7H8i9J0' * 2].join,
      'Slack token' => %w[xox b-1234567890-abcdefghij].join,
      'Stripe live key' => %w[sk_ live_ 4eC39HqLyjWDarjtT1zdp7dc].join,
      'Google API key' => %w[AIza SyD-9tSrke72PouQMnMX-a7eZSW0jkFMBWY].join,
      'Private key' => ['-----BEGIN RSA ', 'PRIVATE KEY-----'].join,
      'OpenAI or Anthropic API key' => ['sk-', 'ant-', 'api03-' * 2, 'x9Y8z7W6v5U4t3S2r1Q0' * 2].join,
      'Buildkite API token' => ['bkua_', '0123456789abcdef0123' * 2].join,
      'Sentry auth token' => ['sntrys_', 'eyJpYXQiOjE3MDAwMDAwMDAuMH0' * 2].join,
      'npm token' => %w[npm_ A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8].join,
      'Linear API key' => ['lin_api_', 'Ab12Cd34Ef56Gh78Ij90' * 2].join # gitleaks:allow
    }.freeze

    GENERIC_SECRET = %w[q8Zr2 LkP0vW7xYt3NbM5cJh9F].join
  end

  describe Danger::SecretsChecker do
    it 'is a plugin' do
      expect(described_class.new(nil)).to be_a Danger::Plugin
    end

    describe 'with Dangerfile' do
      before do
        @dangerfile = testing_dangerfile
        @plugin = @dangerfile.secrets_checker

        allow(@plugin.git).to receive_messages(added_files: [], modified_files: [], deleted_files: [])
        allow(@plugin.github).to receive(:pr_labels).and_return([])
        stub_const('GitDiffStruct', Struct.new(:type, :path, :patch))
      end

      let(:label) { 'secrets reviewed' }

      def stub_added_lines(file, lines, context: [])
        body = context.map { |line| " #{line}" } + lines.map { |line| "+#{line}" }
        patch = <<~PATCH
          diff --git a/#{file} b/#{file}
          index 5794d472..772e2b99 100644
          --- a/#{file}
          +++ b/#{file}
          @@ -10,#{context.count} +10,#{body.count} @@
          #{body.join("\n")}
        PATCH

        allow(@plugin.git).to receive(:modified_files).and_return(@plugin.git.modified_files + [file])
        allow(@plugin.git).to receive(:diff_for_file).with(file).and_return(GitDiffStruct.new('modified', file, patch))
      end

      def check
        @plugin.check_added_secrets(override_label: label)
      end

      SecretsCheckerSpecFixtures::FAKE_SECRETS.each do |kind, secret|
        it "fails on an added #{kind}" do
          stub_added_lines('Config.swift', ["let value = \"#{secret}\""])

          check

          expect(@dangerfile.status_report[:errors].first).to include("| `Config.swift` | 10 | #{kind} |")
        end
      end

      [
        ['Swift', 'Secrets.swift', "static let apiKey = \"#{SecretsCheckerSpecFixtures::GENERIC_SECRET}\""],
        ['Kotlin', 'Secrets.kt', "const val CLIENT_SECRET = \"#{SecretsCheckerSpecFixtures::GENERIC_SECRET}\""],
        ['Objective-C', 'Secrets.m', "NSString *const kAuthToken = @\"#{SecretsCheckerSpecFixtures::GENERIC_SECRET}\";"],
        ['JSON', 'config.json', "  \"apiKey\": \"#{SecretsCheckerSpecFixtures::GENERIC_SECRET}\","],
        ['YAML', 'config.yml', "password: '#{SecretsCheckerSpecFixtures::GENERIC_SECRET}'"],
        ['Ruby', 'config.rb', "{ access_key: '#{SecretsCheckerSpecFixtures::GENERIC_SECRET}' }"]
      ].each do |language, file, line|
        it "fails on a random value assigned to a secret-like name in #{language}" do
          stub_added_lines(file, [line])

          check

          expect(@dangerfile.status_report[:errors].first).to include("| `#{file}` | 10 | #{SecretsChecker::GENERIC_SECRET_KIND} |")
        end
      end

      [
        ['a UUID', 'let token = "123e4567-e89b-12d3-a456-426614174000"'], # gitleaks:allow
        ['a hash assigned to a non-secret name', 'sha256 = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"'],
        ['a reverse-DNS key name', 'static let accessTokenKey = "com.automattic.accessTokenKey"'],
        ['a snake_case key name', 'const val AUTH_TOKEN_PREF = "auth_token_preference_v2"'],
        ['a placeholder', 'API_KEY = "YOUR_API_KEY_HERE_1234567890"'],
        ['an environment variable reference', 'password: "${DATABASE_PASSWORD_2024_PROD}"'],
        ['a template reference', 'api_key: "{{ secrets.API_KEY_2024_PROD }}"'],
        ['a localized string', '"login.password.error" = "The password must be at least 12 characters";'],
        ['a short test value', 'let token = "abc123"'],
        ['a value without digits', 'let secretName = "ThisIsJustAVeryLongName"'],
        ['an npm integrity checksum', '  integrity sha512-Bw0MA5UAKqHHnENsvpdT2bmdL6E+oVUAVaZcqHTwG3nXzHiiF3ITtyG5ZoA1d6gsB54eZQX1kMbm4RNCVhtRVA=='],
        ['a Podfile.lock checksum', '  Alamofire: 2bd6c3d2d3d4b2a3c9e1f0a8b7c6d5e4f3a2b1c0'],
        ['a Package.resolved revision', '        "revision" : "c8ed701b513cf5177118a175d85fbbbcd707ab41",'],
        ['a Git commit SHA in a script', 'TOOLKIT_COMMIT=8ab3d1e0c7f6a5b4c3d2e1f0a9b8c7d6e5f4a3b2'],
        ['a Swift identifier using a secret-like name', 'let tokenRefreshInterval: TimeInterval = 3600'],
        ['an API path', 'static let applicationPasswords = "wp/v2/users/me/application-passwords"'],
        ['a test value with escape sequences', '_ = try CachedJWT(token: "header.\\u{1F600}.signature")'],
        ['a checksum whose name mentions secrets', "A8C_SECRETS_SHA256='2b59604261053d2b57a805c53e3b727c43b750e821b587c0492dee7f717bab24'"]
      ].each do |description, line|
        it "does not flag #{description}" do
          stub_added_lines('Changes.swift', [line])

          check

          expect(@dangerfile).to not_report
        end
      end

      it 'does not flag secrets in removed or context lines' do
        secret = SecretsCheckerSpecFixtures::FAKE_SECRETS['AWS access key ID']
        patch = <<~PATCH
          diff --git a/Config.swift b/Config.swift
          --- a/Config.swift
          +++ b/Config.swift
          @@ -1,2 +1,2 @@
           let kept = "#{secret}"
          -let removed = "#{secret}"
          +let added = "nothing to see"
        PATCH
        allow(@plugin.git).to receive(:modified_files).and_return(['Config.swift'])
        allow(@plugin.git).to receive(:diff_for_file).with('Config.swift').and_return(GitDiffStruct.new('modified', 'Config.swift', patch))

        check

        expect(@dangerfile).to not_report
      end

      it 'reports the line number in the new file, counting context lines and skipping removed ones' do
        stub_added_lines('Config.swift', ['let one = 1', "let key = \"#{SecretsCheckerSpecFixtures::FAKE_SECRETS['Google API key']}\""], context: %w[a b])

        check

        expect(@dangerfile.status_report[:errors].first).to include('| `Config.swift` | 13 | Google API key |')
      end

      it 'flags an added line that starts with ++ inside a hunk' do
        stub_added_lines('notes.txt', ["++ #{SecretsCheckerSpecFixtures::FAKE_SECRETS['AWS access key ID']}"])

        check

        expect(@dangerfile.status_report[:errors].first).to include('| `notes.txt` | 10 | AWS access key ID |')
      end

      it 'never echoes the secret value in the report' do
        secret = SecretsCheckerSpecFixtures::FAKE_SECRETS['GitHub token']
        stub_added_lines('Config.swift', ["let token = \"#{secret}\""])

        check

        expect(@dangerfile.status_report[:errors].join).not_to include(secret)
      end

      it 'lists every finding across files in a single failure that names the override label' do
        stub_added_lines('A.swift', ["let a = \"#{SecretsCheckerSpecFixtures::FAKE_SECRETS['AWS access key ID']}\""])
        stub_added_lines('B.kt', ["val b = \"#{SecretsCheckerSpecFixtures::FAKE_SECRETS['Slack token']}\""])

        check

        expect(@dangerfile.status_report[:errors]).to eq([
                                                           <<~MESSAGE.chomp + "\n\n#{format(SecretsChecker::FAILURE_INSTRUCTIONS_FORMAT, label)}"
                                                             #{SecretsChecker::FAILURE_INTRO}

                                                             | File | Line | Looks like |
                                                             | --- | --- | --- |
                                                             | `A.swift` | 10 | AWS access key ID |
                                                             | `B.kt` | 10 | Slack token |
                                                           MESSAGE
                                                         ])
        expect(@dangerfile.status_report[:warnings]).to be_empty
      end

      it 'warns instead of failing when the PR has the override label, in any case' do
        allow(@plugin.github).to receive(:pr_labels).and_return(['Secrets Reviewed'])
        stub_added_lines('A.swift', ["let a = \"#{SecretsCheckerSpecFixtures::FAKE_SECRETS['AWS access key ID']}\""])

        check

        expect(@dangerfile.status_report[:errors]).to be_empty
        expect(@dangerfile.status_report[:warnings].first).to start_with(format(SecretsChecker::WARNING_FORMAT, label))
      end

      it 'does nothing when no line looks like a secret' do
        stub_added_lines('A.swift', ['let greeting = "Hello, World!"'])

        check

        expect(@dangerfile).to not_report
      end

      it 'checks additional patterns' do
        stub_added_lines('A.swift', ['let zendesk = "zd_app_0123456789abcdef0123456789abcdef"'])

        @plugin.check_added_secrets(override_label: label, additional_patterns: { 'Zendesk app ID' => /\bzd_app_[a-f0-9]{32}\b/ })

        expect(@dangerfile.status_report[:errors].first).to include('| `A.swift` | 10 | Zendesk app ID |')
      end

      it 'skips files matching the ignored globs' do
        stub_added_lines('Tests/fixtures/keys.json', ["\"key\": \"#{SecretsCheckerSpecFixtures::FAKE_SECRETS['AWS access key ID']}\""])

        @plugin.check_added_secrets(override_label: label, ignored_files: ['**/fixtures/**'])

        expect(@dangerfile).to not_report
      end

      it 'scans added files, not only modified ones' do
        allow(@plugin.git).to receive(:added_files).and_return(['New.swift'])
        patch = "diff --git a/New.swift b/New.swift\nnew file mode 100644\n--- /dev/null\n+++ b/New.swift\n@@ -0,0 +1 @@\n+let k = \"#{SecretsCheckerSpecFixtures::FAKE_SECRETS['AWS access key ID']}\"\n"
        allow(@plugin.git).to receive(:diff_for_file).with('New.swift').and_return(GitDiffStruct.new('new', 'New.swift', patch))

        check

        expect(@dangerfile.status_report[:errors].first).to include('| `New.swift` | 1 | AWS access key ID |')
      end
    end
  end
end
