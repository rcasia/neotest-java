local assertions = require("tests.assertions")
local eq = assertions.eq

local Path = require("neotest-java.model.path")

local MethodIdResolver = require("neotest-java.method_id_resolver")

describe("Method Id Resolver", function()
	local module_dir = Path("my_module_dir")
	--- @type neotest-java.ClasspathProvider
	local fake_classpath_provider = {
		get_classpath = function(base_dir)
			eq(module_dir, base_dir, "base_dir should be passed correctly")
			return "my_classpath"
		end,
	}
	local fake_command_executor_invocations

	--- @return neotest-java.CommandExecutor
	local fake_command_executor = function(expected_result)
		return {
			execute_command = function(command, args)
				fake_command_executor_invocations[#fake_command_executor_invocations + 1] =
					{ command = command, args = args }

				return expected_result
			end,
		}
	end
	--- @type neotest-java.LspBinaries
	local fake_binaries = {
		javap = function(_cwd)
			return Path("/fake/javap")
		end,

		java = function(_cwd)
			return Path("/fake/java")
		end,
	}

	before_each(function()
		fake_command_executor_invocations = {}
	end)

	it("runs javap command correctly", function()
		local fake_platform = function(_feature)
			return false
		end

		local resolver = MethodIdResolver({ --
			binaries = fake_binaries,
			classpath_provider = fake_classpath_provider,
			command_executor = fake_command_executor({
				stdout = [[
    Compiled from "Something1Test.java"
    public class com.example.application.Something1Test {
        public com.example.application.Something1Test();
        void testSomething();
        void testSomething1();
        void someMonths_scv(int, java.lang.String, java.lang.Integer, com.example.application.model.TestArgs$Role);
        void someMonths_enum(com.example.application.Something1Test$TestMonth);
        void testPersonFromCsv(com.example.model.Person);
        void testPersonAge(com.example.model.Person);
        static java.util.stream.Stream<com.example.model.Person> personProvider();
    }
				]],
				stderr = "",
				exit_code = 0,
			}),
			platform = fake_platform,
		})

		resolver.resolve_complete_method_id("com.example.ExampleTest", "someMonths_scv", module_dir)

		eq(1, #fake_command_executor_invocations, "command_executor should be invoked once")
		eq({
			command = "bash",
			args = { "-c", Path("/fake/javap"):to_string() .. " -cp 'my_classpath' 'com.example.ExampleTest'" },
		}, fake_command_executor_invocations[1])
	end)

	it("runs javap directly on Windows", function()
		local fake_platform = function(feature)
			return feature == "win32"
		end

		local resolver = MethodIdResolver({
			binaries = fake_binaries,
			classpath_provider = fake_classpath_provider,
			command_executor = fake_command_executor({
				stdout = [[
    Compiled from "Something1Test.java"
    public class com.example.application.Something1Test {
        void someMonths_scv(int, java.lang.String);
    }
				]],
				stderr = "",
				exit_code = 0,
			}),
			platform = fake_platform,
		})

		resolver.resolve_complete_method_id("com.example.ExampleTest", "someMonths_scv", module_dir)

		eq(1, #fake_command_executor_invocations, "command_executor should be invoked once")
		eq({
			command = Path("/fake/javap"):to_string(),
			args = { "-cp", "my_classpath", "com.example.ExampleTest" },
		}, fake_command_executor_invocations[1])
	end)

	it("resolves the complete method ids", function()
		local fake_platform = function(_feature)
			return false
		end

		local resolver = MethodIdResolver({ --
			binaries = fake_binaries,
			classpath_provider = fake_classpath_provider,
			command_executor = fake_command_executor({
				stdout = [[
    Compiled from "Something1Test.java"
    public class com.example.application.Something1Test {
        public com.example.application.Something1Test();
        void testSomething();
        void testSomething1();
        void someMonths_scv(int, java.lang.String, java.lang.Integer, com.example.application.model.TestArgs$Role);
        void someMonths_enum(com.example.application.Something1Test$TestMonth);
        void testPersonFromCsv(com.example.model.Person);
        void testPersonAge(com.example.model.Person);
        static java.util.stream.Stream<com.example.model.Person> personProvider();
    }
				]],
				stderr = "",
				exit_code = 0,
			}),
			platform = fake_platform,
		})

		eq(
			"someMonths_scv(int, java.lang.String, java.lang.Integer, com.example.application.model.TestArgs$Role)",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "someMonths_scv", module_dir)
		)
		eq(
			"testSomething()",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "testSomething", module_dir)
		)
		eq(
			"testSomething1()",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "testSomething1", module_dir)
		)
		eq(
			"testPersonAge(com.example.model.Person)",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "testPersonAge", module_dir)
		)
		eq(
			"personProvider()",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "personProvider", module_dir)
		)
	end)

	it("erases generic type arguments from the parameter types", function()
		local fake_platform = function(_feature)
			return false
		end

		local resolver = MethodIdResolver({
			binaries = fake_binaries,
			classpath_provider = fake_classpath_provider,
			command_executor = fake_command_executor({
				stdout = [[
    Compiled from "Something1Test.java"
    public class com.example.application.Something1Test {
        void with_map(java.lang.String, java.util.Map<java.lang.String, java.lang.Object>);
        void with_nested(java.util.List<java.util.Map<java.lang.String, java.lang.Object>>, int);
        void with_wildcard(java.util.List<? extends java.lang.Number>, java.util.Map<?, ?>);
        void with_array(java.util.List<java.lang.String>[], int);
        void with_nothing_generic(java.lang.String, int);
    }
				]],
				stderr = "",
				exit_code = 0,
			}),
			platform = fake_platform,
		})

		-- JUnit loads every parameter type with Class.forName, so the type arguments have to go: a selector with
		-- `java.util.Map<java.lang.String, java.lang.Object>` fails with "Failed to load parameter type"
		eq(
			"with_map(java.lang.String, java.util.Map)",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "with_map", module_dir)
		)
		eq(
			"with_nested(java.util.List, int)",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "with_nested", module_dir)
		)
		eq(
			"with_wildcard(java.util.List, java.util.Map)",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "with_wildcard", module_dir)
		)
		eq(
			"with_array(java.util.List[], int)",
			resolver.resolve_complete_method_id("com.example.ExampleTest", "with_array", module_dir)
		)
	end)

	it("caches javap_path per module_dir instead of reusing the first-resolved one", function()
		local fake_platform = function(_feature)
			return false
		end

		local module_dir_a = Path("module_a")
		local module_dir_b = Path("module_b")

		--- @type neotest-java.ClasspathProvider
		local multi_module_classpath_provider = {
			get_classpath = function(_base_dir)
				return "my_classpath"
			end,
		}

		--- @type neotest-java.LspBinaries
		local multi_module_binaries = {
			javap = function(cwd)
				if cwd:to_string() == module_dir_a:to_string() then
					return Path("/fake/javap-a")
				end
				return Path("/fake/javap-b")
			end,

			java = function(_cwd)
				return Path("/fake/java")
			end,
		}

		local resolver = MethodIdResolver({
			binaries = multi_module_binaries,
			classpath_provider = multi_module_classpath_provider,
			command_executor = fake_command_executor({
				stdout = [[
    Compiled from "Something1Test.java"
    public class com.example.application.Something1Test {
        void someMonths_scv(int, java.lang.String);
    }
				]],
				stderr = "",
				exit_code = 0,
			}),
			platform = fake_platform,
		})

		-- resolve for module_dir_a first
		resolver.resolve_complete_method_id("com.example.ExampleTest", "someMonths_scv", module_dir_a)
		-- then resolve for module_dir_b, which should use its own javap path, not module_a's
		resolver.resolve_complete_method_id("com.example.ExampleTest", "someMonths_scv", module_dir_b)
		-- resolve for module_dir_a again to ensure it still uses its own cached javap path
		resolver.resolve_complete_method_id("com.example.ExampleTest", "someMonths_scv", module_dir_a)

		eq(3, #fake_command_executor_invocations, "command_executor should be invoked three times")
		eq("bash", fake_command_executor_invocations[1].command, "first invocation should use module_a's javap path")
		eq(
			{ "-c", Path("/fake/javap-a"):to_string() .. " -cp 'my_classpath' 'com.example.ExampleTest'" },
			fake_command_executor_invocations[1].args
		)
		eq(
			{ "-c", Path("/fake/javap-b"):to_string() .. " -cp 'my_classpath' 'com.example.ExampleTest'" },
			fake_command_executor_invocations[2].args,
			"second invocation should use module_b's own javap path, not a stale module_a path"
		)
		eq(
			{ "-c", Path("/fake/javap-a"):to_string() .. " -cp 'my_classpath' 'com.example.ExampleTest'" },
			fake_command_executor_invocations[3].args,
			"third invocation should still use module_a's cached javap path"
		)
	end)
end)
