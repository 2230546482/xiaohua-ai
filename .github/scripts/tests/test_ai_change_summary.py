from __future__ import annotations

import http.client
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import patch

SCRIPT_DIR = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "ai_change_summary", SCRIPT_DIR / "ai_change_summary.py"
)
assert SPEC and SPEC.loader
ai = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = ai
SPEC.loader.exec_module(ai)


class EnvTests(unittest.TestCase):
    def test_env_falls_back_to_windows_user_environment(self) -> None:
        with patch.dict(os.environ, {}, clear=True), patch.object(
            ai, "_windows_user_env", return_value="from-registry"
        ):
            self.assertEqual(ai.env("LLM_API_KEY"), "from-registry")

    def test_env_uses_process_environment_first(self) -> None:
        with patch.dict(os.environ, {"LLM_API_KEY": "from-process"}, clear=True), patch.object(
            ai, "_windows_user_env", return_value="from-registry"
        ):
            self.assertEqual(ai.env("LLM_API_KEY"), "from-process")


class RedactionTests(unittest.TestCase):
    def test_redacts_common_tokens(self) -> None:
        text = (
            "ghp_" + "a" * 24 + "\n"
            "sk-" + "b" * 24 + "\n"
            "AKIA" + "C" * 16 + "\n"
            "xoxb-" + "1234567890" + "\n"
            "password=super-secret\n"
        )
        result = ai.redact_secrets(text)
        self.assertNotIn("a" * 24, result)
        self.assertNotIn("b" * 24, result)
        self.assertNotIn("C" * 16, result)
        self.assertNotIn("super-secret", result)
        self.assertIn("[REDACTED_", result)

    def test_redacts_json_secret_fields(self) -> None:
        text = '{"api_key": "abc123", "password": "hunter2"}'
        result = ai.redact_secrets(text)
        self.assertNotIn("abc123", result)
        self.assertNotIn("hunter2", result)
        self.assertEqual(result.count("[REDACTED]"), 2)

    def test_redacts_private_key_block(self) -> None:
        text = (
            "-----BEGIN RSA PRIVATE KEY-----\n"
            "very-secret-body\n"
            "-----END RSA PRIVATE KEY-----"
        )
        self.assertEqual(ai.redact_secrets(text), "[REDACTED_PRIVATE_KEY]")


class JsonTests(unittest.TestCase):
    def test_extracts_json_from_code_fence(self) -> None:
        parsed = ai.extract_json_object(
            '```json\n{"title": "x", "summary": "y"}\n```'
        )
        self.assertEqual(parsed["title"], "x")

    def test_extracts_json_from_surrounding_text(self) -> None:
        parsed = ai.extract_json_object(
            '下面是结果：\n{"title": "x", "changes": []}\n谢谢'
        )
        self.assertEqual(parsed["changes"], [])

    def test_invalid_json_raises(self) -> None:
        with self.assertRaises(ai.SummaryError):
            ai.extract_json_object("no json here")


class SummaryTests(unittest.TestCase):
    def test_normalize_drops_html_and_caps_lists(self) -> None:
        raw = {
            "title": "<script>alert(1)</script>标题",
            "summary": "概述",
            "changes": [
                {"area": "api", "description": "<b>修复</b>接口"},
                "x",
            ],
            "impact": ["a"] * 20,
            "verification": ["pytest"],
            "risks": [],
        }
        result = ai.normalize_summary(raw)
        self.assertNotIn("<script>", result["title"])
        self.assertNotIn("<b>", result["changes"][0]["description"])
        self.assertEqual(len(result["impact"]), 8)

    def test_placeholder_description_detection(self) -> None:
        for value in ["", "1", "111", "test", "修改", "更新", "  111  "]:
            self.assertTrue(ai.looks_like_placeholder_description(value), value)
        for value in [
            "修复登录接口 token 刷新逻辑",
            "本次更新调整了 PAU 国策树并补充本地化",
            "https://github.com/example/repo/pull/1",
        ]:
            self.assertFalse(ai.looks_like_placeholder_description(value), value)

    def test_normalize_reads_meaningless_description_flag(self) -> None:
        result = ai.normalize_summary(
            {
                "title": "测试",
                "summary": "测试",
                "description_is_meaningless": True,
            }
        )
        self.assertTrue(result["description_is_meaningless"])

    def test_upsert_preserves_human_text_and_replaces_once(self) -> None:
        old_block = f"{ai.SUMMARY_START}\nold\n{ai.SUMMARY_END}"
        new_block = f"{ai.SUMMARY_START}\nnew\n{ai.SUMMARY_END}"
        existing = f"人工填写的说明\n\n{old_block}"
        updated = ai.upsert_marker(existing, new_block)
        self.assertIn("人工填写的说明", updated)
        self.assertIn("\nnew\n", updated)
        self.assertNotIn("\nold\n", updated)
        self.assertEqual(ai.upsert_marker(updated, new_block), updated)

    def test_render_contains_sections_and_cannot_break_marker(self) -> None:
        change = ai.ChangeSet(
            event_name="pull_request_target",
            title="测试",
            identifier="PR #1",
            files=[ai.FileChange("a.py", additions=1, deletions=2, patch="+x")],
        )
        summary = {
            "title": "修复",
            "summary": f"注入 {ai.SUMMARY_END} 文本",
            "changes": [{"area": "a.py", "description": "改了逻辑"}],
            "impact": ["接口"],
            "verification": ["运行测试"],
            "risks": [],
        }
        block = ai.render_summary(summary, change, "test-model", "")
        self.assertTrue(block.startswith(ai.SUMMARY_START))
        self.assertTrue(block.endswith(ai.SUMMARY_END))
        self.assertEqual(block.count(ai.SUMMARY_END), 1)
        self.assertIn("### 主要改动", block)
        self.assertIn("建议验证", block)


class ChangePayloadTests(unittest.TestCase):
    def test_sensitive_and_generated_files_are_not_sent(self) -> None:
        with patch.dict(os.environ, {"MAX_DIFF_CHARS": "1000"}, clear=False):
            changes = ai.build_file_changes(
                [
                    {
                        "filename": ".env",
                        "status": "modified",
                        "additions": 1,
                        "deletions": 0,
                        "patch": "+LLM_API_KEY=secret",
                    },
                    {
                        "filename": "package-lock.json",
                        "status": "modified",
                        "additions": 5,
                        "deletions": 5,
                        "patch": "+lock",
                    },
                    {
                        "filename": "src/main.py",
                        "status": "modified",
                        "additions": 1,
                        "deletions": 0,
                        "patch": "+print('ok')",
                    },
                ]
            )
        self.assertFalse(changes[0].patch)
        self.assertIn("敏感", changes[0].omitted_reason)
        self.assertFalse(changes[1].patch)
        self.assertIn("生成", changes[1].omitted_reason)
        self.assertEqual(changes[2].patch, "+print('ok')")
        self.assertTrue(any(item.patch for item in changes))

    def test_deterministic_summary_groups_status(self) -> None:
        change = ai.ChangeSet(
            event_name="push",
            title="提交标题",
            identifier="commit abc",
            commits=[{"message": "提交标题", "author": "dev"}],
            files=[
                ai.FileChange("a.py", status="added", additions=3),
                ai.FileChange("b.py", status="modified", additions=1, deletions=1),
            ],
            truncated=True,
        )
        summary = ai.deterministic_summary(change)
        self.assertIn("2 个文件", summary["summary"])
        self.assertEqual(len(summary["changes"]), 2)


class FakeHttpResponse:
    def __init__(self, payload: dict) -> None:
        self._body = json.dumps(payload).encode("utf-8")

    def read(self) -> bytes:
        return self._body

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback) -> bool:
        return False


class MainFlowTests(unittest.TestCase):
    def test_pull_request_event_updates_pr_body(self) -> None:
        event = {
            "pull_request": {
                "number": 7,
                "title": "更新功能",
                "head": {
                    "repo": {"full_name": "acme/repo"},
                    "sha": "headsha",
                },
                "base": {"sha": "basesha"},
            }
        }
        pr = {
            "number": 7,
            "title": "更新功能",
            "body": "人工填写的背景说明",
            "state": "open",
            "head": {"repo": {"full_name": "acme/repo"}, "sha": "headsha"},
            "base": {"sha": "basesha"},
        }
        files = [
            {
                "filename": "src/app.py",
                "status": "modified",
                "additions": 2,
                "deletions": 1,
                "patch": "+new_line\n-old_line",
            }
        ]
        commits = [{"commit": {"message": "更新逻辑", "author": {"name": "dev"}}}]
        captured_patch = {}

        def fake_urlopen(request, timeout=0):
            url = request.full_url
            method = request.get_method()
            if url.startswith("https://api.github.com/repos/acme/repo/pulls/7/files"):
                return FakeHttpResponse(files)
            if url.startswith("https://api.github.com/repos/acme/repo/pulls/7/commits"):
                return FakeHttpResponse(commits)
            if url.startswith("https://api.github.com/repos/acme/repo/pulls/7"):
                if method == "PATCH":
                    captured_patch.update(json.loads(request.data.decode("utf-8")))
                    return FakeHttpResponse({"number": 7})
                return FakeHttpResponse(pr)
            if url == "https://llm.example/v1/chat/completions":
                content = json.dumps(
                    {
                        "title": "更新应用逻辑",
                        "summary": "调整了应用逻辑。",
                        "changes": [{"area": "src", "description": "修改 app.py"}],
                        "impact": ["应用行为"],
                        "verification": ["运行测试"],
                        "risks": [],
                    },
                    ensure_ascii=False,
                )
                return FakeHttpResponse(
                    {"choices": [{"message": {"content": content}}]}
                )
            raise AssertionError(f"unexpected request: {method} {url}")

        with tempfile.TemporaryDirectory() as tmp:
            event_path = Path(tmp) / "event.json"
            event_path.write_text(json.dumps(event), encoding="utf-8")
            with patch.dict(
                os.environ,
                {
                    "GITHUB_TOKEN": "gh-token",
                    "GITHUB_REPOSITORY": "acme/repo",
                    "GITHUB_EVENT_NAME": "pull_request_target",
                    "GITHUB_EVENT_PATH": str(event_path),
                    "LLM_API_KEY": "test-key",
                    "LLM_BASE_URL": "https://llm.example/v1",
                    "LLM_MODEL": "test-model",
                },
                clear=False,
            ), patch("urllib.request.urlopen", side_effect=fake_urlopen):
                exit_code = ai.main()

        self.assertEqual(exit_code, 0)
        body = captured_patch.get("body", "")
        self.assertIn("人工填写的背景说明", body)
        self.assertIn(ai.SUMMARY_START, body)
        self.assertIn("更新应用逻辑", body)


    def test_push_without_pr_writes_step_summary(self) -> None:
        event = {
            "before": "abc123",
            "after": "def456",
            "ref": "refs/heads/feature/demo",
            "head_commit": {"commit": {"message": "演示推送"}},
        }
        compare = {
            "total_commits": 1,
            "commits": [
                {"commit": {"message": "演示推送", "author": {"name": "dev"}}}
            ],
            "files": [
                {
                    "filename": "src/app.py",
                    "status": "modified",
                    "additions": 1,
                    "deletions": 0,
                    "patch": "+new_line",
                }
            ],
        }
        def fake_urlopen(request, timeout=0):
            url = request.full_url
            method = request.get_method()
            if url.startswith("https://api.github.com/repos/acme/repo/commits/def456/pulls"):
                return FakeHttpResponse([])
            if url.startswith("https://api.github.com/repos/acme/repo/compare/abc123...def456"):
                return FakeHttpResponse(compare)
            if url == "https://llm.example/v1/chat/completions":
                content = json.dumps(
                    {
                        "title": "演示推送",
                        "summary": "修改了应用。",
                        "changes": [{"area": "src", "description": "新增一行"}],
                        "impact": [],
                        "verification": [],
                        "risks": [],
                    },
                    ensure_ascii=False,
                )
                return FakeHttpResponse(
                    {"choices": [{"message": {"content": content}}]}
                )
            raise AssertionError(f"unexpected request: {method} {url}")

        with tempfile.TemporaryDirectory() as tmp:
            event_path = Path(tmp) / "event.json"
            summary_path = Path(tmp) / "summary.md"
            event_path.write_text(json.dumps(event), encoding="utf-8")
            with patch.dict(
                os.environ,
                {
                    "GITHUB_TOKEN": "gh-token",
                    "GITHUB_REPOSITORY": "acme/repo",
                    "GITHUB_EVENT_NAME": "push",
                    "GITHUB_EVENT_PATH": str(event_path),
                    "GITHUB_STEP_SUMMARY": str(summary_path),
                    "LLM_API_KEY": "test-key",
                    "LLM_BASE_URL": "https://llm.example/v1",
                    "LLM_MODEL": "test-model",
                },
                clear=False,
            ), patch("urllib.request.urlopen", side_effect=fake_urlopen):
                exit_code = ai.main()
            summary_text = summary_path.read_text(encoding="utf-8")

        self.assertEqual(exit_code, 0)
        self.assertIn(ai.SUMMARY_START, summary_text)
        self.assertIn("演示推送", summary_text)


class EndpointTests(unittest.TestCase):
    def test_chat_completions_url_normalization(self) -> None:
        with patch.dict(os.environ, {"LLM_BASE_URL": "https://example.com/v1"}):
            self.assertEqual(
                ai._chat_completions_url(),
                "https://example.com/v1/chat/completions",
            )
        with patch.dict(os.environ, {"LLM_BASE_URL": "https://example.com"}):
            self.assertEqual(
                ai._chat_completions_url(),
                "https://example.com/v1/chat/completions",
            )
        with patch.dict(
            os.environ, {"LLM_BASE_URL": "https://example.com/custom/chat/completions"}
        ):
            self.assertEqual(
                ai._chat_completions_url(),
                "https://example.com/custom/chat/completions",
            )
        with patch.dict(
            os.environ, {"LLM_BASE_URL": "https://open.bigmodel.cn/api/paas/v4"}
        ):
            self.assertEqual(
                ai._chat_completions_url(),
                "https://open.bigmodel.cn/api/paas/v4/chat/completions",
            )
        with patch.dict(
            os.environ,
            {
                "LLM_BASE_URL": (
                    "https://example.openai.azure.com/openai/deployments/demo/"
                    "chat/completions?api-version=2024-06-01"
                )
            },
        ):
            self.assertEqual(
                ai._chat_completions_url(),
                "https://example.openai.azure.com/openai/deployments/demo/"
                "chat/completions?api-version=2024-06-01",
            )

    def test_call_llm_parses_model_json(self) -> None:
        change = ai.ChangeSet(
            event_name="pull_request_target",
            title="测试 PR",
            identifier="PR #2",
            files=[ai.FileChange("a.py", additions=1, patch="+x = 1")],
        )
        captured = {}

        def fake_urlopen(request, timeout=0):
            captured["url"] = request.full_url
            captured["auth"] = request.get_header("Authorization")
            captured["body"] = json.loads(request.data.decode("utf-8"))
            content = json.dumps(
                {
                    "title": "修复逻辑",
                    "summary": "调整了变量。",
                    "changes": [{"area": "a.py", "description": "新增变量"}],
                    "impact": [],
                    "verification": ["检查变量"],
                    "risks": [],
                },
                ensure_ascii=False,
            )
            return FakeHttpResponse(
                {"choices": [{"message": {"content": content}}]}
            )

        with patch.dict(
            os.environ,
            {
                "LLM_API_KEY": "test-key",
                "LLM_BASE_URL": "https://example.com/v1",
                "LLM_MODEL": "test-model",
            },
            clear=False,
        ), patch("urllib.request.urlopen", side_effect=fake_urlopen):
            result = ai.call_llm(change)

        self.assertEqual(captured["url"], "https://example.com/v1/chat/completions")
        self.assertEqual(captured["auth"], "Bearer test-key")
        self.assertEqual(captured["body"]["model"], "test-model")
        self.assertEqual(result["title"], "修复逻辑")
        self.assertNotIn("test-key", json.dumps(captured["body"]))

    def test_defaults_use_deepseek(self) -> None:
        with patch.dict(os.environ, {}, clear=True), patch.object(
            ai, "_windows_user_env", return_value=""
        ):
            self.assertEqual(
                ai._chat_completions_url(),
                "https://api.deepseek.com/v1/chat/completions",
            )
            self.assertEqual(
                ai._responses_url(),
                "https://api.deepseek.com/v1/responses",
            )
            self.assertEqual(ai._model_name(), "deepseek-chat")

    def test_responses_url_normalization(self) -> None:
        with patch.dict(
            os.environ, {"LLM_BASE_URL": "https://example.com/v1"}
        ):
            self.assertEqual(
                ai._responses_url(),
                "https://example.com/v1/responses",
            )
        with patch.dict(
            os.environ, {"LLM_BASE_URL": "https://example.com"}
        ):
            self.assertEqual(
                ai._responses_url(),
                "https://example.com/v1/responses",
            )
        with patch.dict(
            os.environ,
            {"LLM_BASE_URL": "https://example.com/v1/responses"},
        ):
            self.assertEqual(
                ai._responses_url(),
                "https://example.com/v1/responses",
            )

    def test_falls_back_to_responses_api_on_404(self) -> None:
        change = ai.ChangeSet(
            event_name="pull_request_target",
            title="测试回退",
            identifier="PR #3",
            files=[ai.FileChange("a.py", additions=1, patch="+x = 2")],
        )
        urls: list[str] = []
        captured_body = {}

        def fake_urlopen(request, timeout=0):
            urls.append(request.full_url)
            if request.full_url.endswith("/chat/completions"):
                raise urllib.error.HTTPError(
                    request.full_url,
                    404,
                    "Not Found",
                    hdrs=None,
                    fp=io.BytesIO(b'{"error":"not found"}'),
                )
            captured_body.update(json.loads(request.data.decode("utf-8")))
            content = json.dumps(
                {
                    "title": "回退成功",
                    "summary": "通过 responses 接口完成解析。",
                    "changes": [{"area": "a.py", "description": "更新常量"}],
                    "impact": [],
                    "verification": [],
                    "risks": [],
                },
                ensure_ascii=False,
            )
            return FakeHttpResponse(
                {
                    "output": [
                        {
                            "type": "message",
                            "content": [{"type": "output_text", "text": content}],
                        }
                    ]
                }
            )

        with patch.dict(
            os.environ,
            {
                "LLM_API_KEY": "test-key",
                "LLM_BASE_URL": "https://example.com/v1",
                "LLM_MODEL": "test-model",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""), patch(
            "urllib.request.urlopen", side_effect=fake_urlopen
        ):
            result = ai.call_llm(change)

        self.assertEqual(
            urls,
            [
                "https://example.com/v1/chat/completions",
                "https://example.com/v1/responses",
            ],
        )
        self.assertEqual(captured_body["model"], "test-model")
        self.assertIn("instructions", captured_body)
        self.assertEqual(result["title"], "回退成功")

    def test_wire_api_responses_calls_responses_directly(self) -> None:
        urls: list[str] = []

        def fake_urlopen(request, timeout=0):
            urls.append(request.full_url)
            return FakeHttpResponse({"output_text": '{"ok": true}'})

        with patch.dict(
            os.environ,
            {
                "LLM_API_KEY": "test-key",
                "LLM_BASE_URL": "https://example.com/v1",
                "LLM_MODEL": "test-model",
                "LLM_WIRE_API": "responses",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""), patch(
            "urllib.request.urlopen", side_effect=fake_urlopen
        ):
            content = ai._chat_completion(
                [
                    {"role": "system", "content": "sys"},
                    {"role": "user", "content": "hi"},
                ]
            )

        self.assertEqual(urls, ["https://example.com/v1/responses"])
        self.assertEqual(content, '{"ok": true}')


COMMIT_SPEC = importlib.util.spec_from_file_location(
    "ai_commit_message", SCRIPT_DIR / "ai_commit_message.py"
)
assert COMMIT_SPEC and COMMIT_SPEC.loader
commit_msg = importlib.util.module_from_spec(COMMIT_SPEC)
sys.modules[COMMIT_SPEC.name] = commit_msg
COMMIT_SPEC.loader.exec_module(commit_msg)


class CommitMessageCodexBackendTests(unittest.TestCase):
    def test_default_backend_is_api(self) -> None:
        with patch.dict(os.environ, {}, clear=True), patch.object(
            ai, "_windows_user_env", return_value=""
        ):
            self.assertEqual(commit_msg.commit_backend(), "api")

    def test_build_codex_cmd_sets_safe_flags_and_optional_model(self) -> None:
        with patch.dict(
            os.environ,
            {
                "AI_COMMIT_MSG_CODEX_REASONING_EFFORT": "minimal",
                "AI_COMMIT_MSG_CODEX_MODEL": "demo-model",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""):
            cmd = commit_msg.build_codex_cmd(
                "codex", Path("/tmp/work"), Path("/tmp/out.txt")
            )
        self.assertEqual(cmd[:2], ["codex", "exec"])
        self.assertIn("read-only", cmd)
        self.assertIn("--skip-git-repo-check", cmd)
        self.assertIn("--ephemeral", cmd)
        self.assertIn("model_reasoning_effort=minimal", cmd)
        self.assertIn("-m", cmd)
        self.assertIn("demo-model", cmd)
        self.assertEqual(cmd[-1], "-")

    def test_build_codex_env_wildcard_clears_proxy_vars(self) -> None:
        with patch.dict(
            os.environ,
            {
                "HTTP_PROXY": "http://127.0.0.1:7890",
                "HTTPS_PROXY": "http://127.0.0.1:7890",
                "AI_COMMIT_MSG_CODEX_NO_PROXY": "*",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""):
            env_map = commit_msg.build_codex_env()
        self.assertNotIn("HTTP_PROXY", env_map)
        self.assertNotIn("HTTPS_PROXY", env_map)
        self.assertEqual(env_map.get("NO_PROXY"), "*")
        self.assertEqual(env_map.get("no_proxy"), "*")

    def test_codex_backend_rewrites_placeholder_without_llm_api_key(self) -> None:
        captured: dict[str, object] = {}

        def fake_run(cmd, **kwargs):
            captured["cmd"] = cmd
            captured["input"] = kwargs.get("input", "")
            out_idx = cmd.index("-o") + 1
            Path(cmd[out_idx]).write_text(
                json.dumps(
                    {
                        "is_meaningless": True,
                        "reason": "原信息只有数字",
                        "subject": "优化本地提交钩子后端支持",
                        "body": "- 新增可选 codex 本地执行后端",
                    },
                    ensure_ascii=False,
                ),
                encoding="utf-8",
            )

            class FakeCompleted:
                returncode = 0
                stdout = ""
                stderr = ""

            return FakeCompleted()

        with tempfile.TemporaryDirectory() as tmp:
            msg_file = Path(tmp) / "COMMIT_EDITMSG"
            msg_file.write_text("111\n", encoding="utf-8")
            fake_bin = Path(tmp) / "codex.exe"
            fake_bin.write_text("", encoding="utf-8")

            with patch.dict(
                os.environ,
                {
                    "AI_COMMIT_MSG_BACKEND": "codex",
                    "AI_COMMIT_MSG_CODEX_BIN": str(fake_bin),
                },
                clear=True,
            ), patch.object(ai, "_windows_user_env", return_value=""), patch.object(
                commit_msg,
                "collect_staged_diff",
                return_value=([{"path": "a.py", "diff": "+print(1)"}], 0),
            ), patch.object(
                commit_msg, "run_git", return_value="main"
            ), patch(
                "subprocess.run", side_effect=fake_run
            ):
                code = commit_msg.main(["ai_commit_message.py", str(msg_file), "message"])

            rewritten = msg_file.read_text(encoding="utf-8")

        self.assertEqual(code, 0)
        self.assertIn("优化本地提交钩子后端支持", rewritten)
        self.assertIn("- 新增可选 codex 本地执行后端", rewritten)
        self.assertIn("严禁调用任何工具", str(captured["input"]))

    def test_codex_backend_failure_preserves_original_message(self) -> None:
        def fake_run(cmd, **kwargs):
            class FakeCompleted:
                returncode = 1
                stdout = ""
                stderr = "upstream error"

            return FakeCompleted()

        with tempfile.TemporaryDirectory() as tmp:
            msg_file = Path(tmp) / "COMMIT_EDITMSG"
            msg_file.write_text("111\n", encoding="utf-8")
            fake_bin = Path(tmp) / "codex.exe"
            fake_bin.write_text("", encoding="utf-8")

            with patch.dict(
                os.environ,
                {
                    "AI_COMMIT_MSG_BACKEND": "codex",
                    "AI_COMMIT_MSG_CODEX_BIN": str(fake_bin),
                },
                clear=True,
            ), patch.object(ai, "_windows_user_env", return_value=""), patch.object(
                commit_msg,
                "collect_staged_diff",
                return_value=([{"path": "a.py", "diff": "+print(1)"}], 0),
            ), patch.object(
                commit_msg, "run_git", return_value="main"
            ), patch(
                "subprocess.run", side_effect=fake_run
            ):
                code = commit_msg.main(["ai_commit_message.py", str(msg_file), "message"])

            preserved = msg_file.read_text(encoding="utf-8")

        self.assertEqual(code, 0)
        self.assertEqual(preserved, "111\n")


class ResilienceAndQuotaTests(unittest.TestCase):
    def test_retries_on_read_timeout_and_remote_disconnected(self) -> None:
        calls = {"count": 0}

        def fake_urlopen(request, timeout=0):
            calls["count"] += 1
            if calls["count"] == 1:
                raise http.client.RemoteDisconnected("closed")
            if calls["count"] == 2:
                raise TimeoutError("The read operation timed out")
            return FakeHttpResponse({"choices": [{"message": {"content": "OK"}}]})

        with patch.dict(
            os.environ,
            {
                "LLM_API_KEY": "test-key",
                "LLM_BASE_URL": "https://example.com/v1",
                "LLM_MODEL": "test-model",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""), patch(
            "urllib.request.urlopen", side_effect=fake_urlopen
        ), patch("time.sleep", return_value=None):
            result = ai._chat_completion([{"role": "user", "content": "hi"}])

        self.assertEqual(result, "OK")
        self.assertEqual(calls["count"], 3)

    def test_reasoning_effort_strips_on_unsupported_400(self) -> None:
        bodies: list[dict] = []

        def fake_urlopen(request, timeout=0):
            body = json.loads(request.data.decode("utf-8"))
            bodies.append(body)
            if "reasoning_effort" in body:
                raise urllib.error.HTTPError(
                    request.full_url,
                    400,
                    "Bad Request",
                    hdrs=None,
                    fp=io.BytesIO(b'{"error":"unknown field reasoning_effort"}'),
                )
            return FakeHttpResponse({"choices": [{"message": {"content": "DONE"}}]})

        with patch.dict(
            os.environ,
            {
                "LLM_API_KEY": "test-key",
                "LLM_BASE_URL": "https://example.com/v1",
                "LLM_MODEL": "test-model",
                "LLM_REASONING_EFFORT": "none",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""), patch(
            "urllib.request.urlopen", side_effect=fake_urlopen
        ):
            result = ai._chat_completion([{"role": "user", "content": "hi"}])

        self.assertEqual(result, "DONE")
        self.assertEqual(len(bodies), 2)
        self.assertEqual(bodies[0].get("reasoning_effort"), "none")
        self.assertNotIn("reasoning_effort", bodies[1])

    def test_empty_reasoning_exhausted_response_auto_retries(self) -> None:
        bodies: list[dict] = []

        def fake_urlopen(request, timeout=0):
            body = json.loads(request.data.decode("utf-8"))
            bodies.append(body)
            if len(bodies) == 1:
                return FakeHttpResponse(
                    {
                        "choices": [
                            {
                                "message": {
                                    "role": "assistant",
                                    "content": "",
                                    "reasoning_content": "thinking...",
                                },
                                "finish_reason": "length",
                            }
                        ]
                    }
                )
            return FakeHttpResponse(
                {"choices": [{"message": {"content": '{"ok": true}'}}]}
            )

        with patch.dict(
            os.environ,
            {
                "LLM_API_KEY": "test-key",
                "LLM_BASE_URL": "https://example.com/v1",
                "LLM_MODEL": "test-model",
            },
            clear=True,
        ), patch.object(ai, "_windows_user_env", return_value=""), patch(
            "urllib.request.urlopen", side_effect=fake_urlopen
        ):
            result = ai._chat_completion(
                [{"role": "user", "content": "hi"}], max_tokens=512
            )

        self.assertEqual(result, '{"ok": true}')
        self.assertEqual(len(bodies), 2)
        self.assertGreaterEqual(bodies[1]["max_tokens"], 4096)
        self.assertEqual(bodies[1].get("reasoning_effort"), "none")

    def test_binary_files_do_not_starve_text_diff_quota(self) -> None:
        # 50 个二进制 png 排在前面，不应挤占 max_files=2 的文本 diff 配额
        entries = []
        for i in range(50):
            entries.extend(["M", f"gfx/pic_{i:03d}.png"])
        entries.extend(["M", "localisation/PAU_l_simp_chinese.yml"])
        raw_status = "\0".join(entries) + "\0"

        def fake_run_git(args: list[str]) -> str:
            if args[:3] == ["diff", "--cached", "--name-status"]:
                return raw_status
            if args[:2] == ["diff", "--cached"] and args[-1].endswith(".yml"):
                return "@@ -1 +1 @@\n-old\n+new\n"
            raise AssertionError(f"unexpected git args: {args}")

        with patch.dict(os.environ, {"MAX_FILES": "2"}, clear=False), patch.object(
            commit_msg, "run_git", side_effect=fake_run_git
        ):
            staged_files, omitted = commit_msg.collect_staged_diff()

        self.assertEqual(omitted, 50)
        text_entries = [x for x in staged_files if "diff" in x]
        self.assertEqual(len(text_entries), 1)
        self.assertEqual(text_entries[0]["path"], "localisation/PAU_l_simp_chinese.yml")
        self.assertTrue(any("omitted_summary" in x for x in staged_files))

    def test_binary_only_commit_still_rewrites_placeholder(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            msg_file = Path(tmp) / "COMMIT_EDITMSG"
            msg_file.write_text("111\n", encoding="utf-8")
            with patch.dict(
                os.environ,
                {
                    "AI_COMMIT_MSG_BACKEND": "api",
                    "LLM_API_KEY": "test-key",
                    "LLM_BASE_URL": "https://example.com/v1",
                    "LLM_MODEL": "test-model",
                },
                clear=True,
            ), patch.object(ai, "_windows_user_env", return_value=""), patch.object(
                commit_msg,
                "collect_staged_diff",
                return_value=(
                    [
                        {
                            "path": "gfx/leaders/PAU/ax3.dds",
                            "status": "M",
                            "omitted_reason": "二进制/生成/锁文件，未发送内容",
                        }
                    ],
                    1,
                ),
            ), patch.object(
                commit_msg, "run_git", return_value="main"
            ), patch.object(
                ai,
                "_chat_completion",
                return_value=json.dumps(
                    {
                        "is_meaningless": True,
                        "reason": "纯数字占位",
                        "subject": "更新 PAU 角色立绘资源",
                        "body": "- 更新 gfx/leaders/PAU/ax3.dds 立绘文件",
                    },
                    ensure_ascii=False,
                ),
            ):
                code = commit_msg.main(["ai_commit_message.py", str(msg_file), "message"])
            rewritten = msg_file.read_text(encoding="utf-8")

        self.assertEqual(code, 0)
        self.assertIn("更新 PAU 角色立绘资源", rewritten)


if __name__ == "__main__":
    unittest.main()
