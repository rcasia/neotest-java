local Path = require("neotest-java.model.path")
local Tree = require("neotest.types").Tree

local assertions = require("tests.assertions")
local eq = assertions.eq
local async = require("tests.async_helpers").async

local ProjectNameResolver = require("neotest-java.core.spec_builder.project_name_resolver")

describe("ProjectNameResolver", function()
	local sync_schedule = function(fn)
		fn()
	end

	local function create_test_method_tree()
		local module_dir = Path("/user/home/root")
		local file_path = module_dir:append("src/test/java/Test.java")

		local tree = Tree.from_list({
			id = "Test#myTest()",
			name = "myTest",
			path = file_path:to_string(),
			type = "test",
			name_range = { 3, 7, 3, 13 },
			name_utf16_col = 7,
		}, function(position)
			return position.id
		end)

		return tree, module_dir
	end

	it(
		"resolves the actual JDTLS project name for a test method",
		async(function()
			local module_dir = Path("/user/home/root/inventory-service")
			local file_path = module_dir:append("src/test/java/com/example/CalculatorTest.java")

			local tree = Tree.from_list({
				id = "com.example.CalculatorTest#shouldAddTwoNumbers()",
				name = "shouldAddTwoNumbers",
				path = file_path:to_string(),
				type = "test",
				range = { 8, 4, 12, 5 },
				name_range = { 9, 9, 9, 28 },
			}, function(position)
				return position.id
			end)

			local request_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function(cwd)
					eq(module_dir, cwd)

					return {
						request = function(_, method, params, callback)
							request_count = request_count + 1

							eq("workspace/executeCommand", method)

							eq("vscode.java.resolveElementAtSelection", params.command)

							eq({
								vim.uri_from_fname(file_path:to_string()),
								9,
								9,
							}, params.arguments)

							callback(nil, {
								declaringType = "com.example.CalculatorTest",
								hasMainMethod = false,
								projectName = "com.example-inventory-service",
							})

							return true, 1
						end,
					}
				end,
			})

			local result = resolver.resolve(tree, module_dir)

			eq("com.example-inventory-service", result)
			eq(1, request_count)
		end)
	)

	it(
		"resolves the project name from a file position using its child namespace",
		async(function()
			local module_dir = Path("/user/home/root/inventory-service")
			local file_path = module_dir:append("src/test/java/com/example/CalculatorTest.java")

			local tree = Tree.from_list({
				{
					id = file_path:to_string(),
					name = "CalculatorTest.java",
					path = file_path:to_string(),
					type = "file",
					range = { 0, 0, 15, 0 },
				},
				{
					{
						id = "com.example.CalculatorTest",
						name = "CalculatorTest",
						path = file_path:to_string(),
						type = "namespace",
						range = { 4, 0, 14, 1 },
						name_range = { 4, 6, 4, 20 },
					},
				},
			}, function(position)
				return position.id
			end)

			local request_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function(cwd)
					eq(module_dir, cwd)

					return {
						request = function(_, method, params, callback)
							request_count = request_count + 1

							eq("workspace/executeCommand", method)
							eq("vscode.java.resolveElementAtSelection", params.command)

							eq({
								vim.uri_from_fname(file_path:to_string()),
								4,
								6,
							}, params.arguments)

							callback(nil, {
								declaringType = "com.example.CalculatorTest",
								hasMainMethod = false,
								projectName = "com.example-inventory-service",
							})

							return true, 1
						end,
					}
				end,
			})

			local result = resolver.resolve(tree, module_dir)

			eq("com.example-inventory-service", result)
			eq(1, request_count)
		end)
	)

	it(
		"resolves a directory position using a namespace from the requested module",
		async(function()
			local root = Path("/user/home/root")
			local module_dir = root:append("module-2")

			local first_file = root:append("module-20/src/test/java/com/example/FirstTest.java")

			local second_file = module_dir:append("src/test/java/com/example/SecondTest.java")

			local tree = Tree.from_list({
				{
					id = root:to_string(),
					name = "root",
					path = root:to_string(),
					type = "dir",
				},
				{
					{
						id = first_file:to_string(),
						name = "FirstTest.java",
						path = first_file:to_string(),
						type = "file",
					},
					{
						{
							id = "com.example.FirstTest",
							name = "FirstTest",
							path = first_file:to_string(),
							type = "namespace",
							name_range = { 2, 6, 2, 15 },
						},
					},
				},
				{
					{
						id = second_file:to_string(),
						name = "SecondTest.java",
						path = second_file:to_string(),
						type = "file",
					},
					{
						{
							id = "com.example.SecondTest",
							name = "SecondTest",
							path = second_file:to_string(),
							type = "namespace",
							name_range = { 4, 6, 4, 16 },
						},
					},
				},
			}, function(position)
				return position.id
			end)

			local captured_arguments
			local request_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function(cwd)
					eq(module_dir, cwd)

					return {
						request = function(_, _, params, callback)
							request_count = request_count + 1
							captured_arguments = params.arguments

							callback(nil, {
								projectName = "com.example-module-2",
							})

							return true, 1
						end,
					}
				end,
			})

			local result = resolver.resolve(tree, module_dir)

			eq("com.example-module-2", result)

			eq({
				vim.uri_from_fname(second_file:to_string()),
				4,
				6,
			}, captured_arguments)

			eq(1, request_count)
		end)
	)

	it(
		"resolves a test when the module directory is relative",
		async(function()
			local module_dir = Path(".")
			local file_path = Path(vim.fn.getcwd()):append("src/test/java/com/example/CalculatorTest.java")

			local tree = Tree.from_list({
				id = "com.example.CalculatorTest#shouldAddTwoNumbers()",
				name = "shouldAddTwoNumbers",
				path = file_path:to_string(),
				type = "test",
				name_range = { 9, 9, 9, 28 },
			}, function(position)
				return position.id
			end)

			local request_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function(cwd)
					eq(module_dir, cwd)

					return {
						request = function(_, _, params, callback)
							request_count = request_count + 1

							eq({
								vim.uri_from_fname(file_path:to_string()),
								9,
								9,
							}, params.arguments)

							callback(nil, {
								projectName = "com.example-inventory-service",
							})

							return true, 1
						end,
					}
				end,
			})

			eq("com.example-inventory-service", resolver.resolve(tree, module_dir))

			eq(1, request_count)
		end)
	)

	it(
		"uses the UTF-16 column instead of the byte column for LSP requests",
		async(function()
			local module_dir = Path("/user/home/root/inventory-service")
			local file_path = module_dir:append("src/test/java/com/example/CalculatorTest.java")

			local tree = Tree.from_list({
				id = "com.example.CalculatorTest#myTest()",
				name = "myTest",
				path = file_path:to_string(),
				type = "test",
				name_range = { 1, 33, 1, 39 },
				name_utf16_col = 29,
			}, function(position)
				return position.id
			end)

			local captured_arguments
			local request_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function(cwd)
					eq(module_dir, cwd)

					return {
						request = function(_, _, params, callback)
							request_count = request_count + 1
							captured_arguments = params.arguments

							callback(nil, {
								projectName = "com.example-inventory-service",
							})

							return true, 1
						end,
					}
				end,
			})

			eq("com.example-inventory-service", resolver.resolve(tree, module_dir))

			eq({
				vim.uri_from_fname(file_path:to_string()),
				1,
				29,
			}, captured_arguments)

			eq(1, request_count)
		end)
	)

	it(
		"returns nil without requesting a client when no eligible named position exists",
		async(function()
			local module_dir = Path("/user/home/root")
			local file_path = module_dir:append("src/test/java/Test.java")

			local tree = Tree.from_list({
				id = file_path:to_string(),
				name = "Test.java",
				path = file_path:to_string(),
				type = "file",
			}, function(position)
				return position.id
			end)

			local provider_count = 0
			local schedule_count = 0
			local timeout_count = 0

			local resolver = ProjectNameResolver({
				client_provider = function()
					provider_count = provider_count + 1
					error("Client provider must not be called")
				end,

				schedule = function(fn)
					schedule_count = schedule_count + 1
					fn()
				end,

				defer_fn = function()
					timeout_count = timeout_count + 1
				end,
			})

			eq(nil, resolver.resolve(tree, module_dir))
			eq(0, provider_count)
			eq(0, schedule_count)
			eq(0, timeout_count)
		end)
	)

	it(
		"returns nil when the LSP request returns an error",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function()
					return {
						request = function(_, _, _, callback)
							callback({
								code = -32603,
								message = "Internal error",
							}, nil)

							return true, 1
						end,
					}
				end,
			})

			eq(nil, resolver.resolve(tree, module_dir))
		end)
	)

	it(
		"returns nil when the LSP client rejects the request",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function()
					return {
						request = function()
							return false, nil
						end,
					}
				end,
			})

			eq(nil, resolver.resolve(tree, module_dir))
		end)
	)

	it(
		"returns nil when the LSP request throws an error",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local request_count = 0
			local timeout_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,

				defer_fn = function()
					timeout_count = timeout_count + 1
				end,

				client_provider = function()
					return {
						request = function()
							request_count = request_count + 1
							error("LSP client is shutting down")
						end,
					}
				end,
			})

			eq(nil, resolver.resolve(tree, module_dir))
			eq(1, request_count)
			eq(0, timeout_count)
		end)
	)

	local invalid_responses = {
		{ name = "nil response", response = nil },
		{ name = "empty table", response = {} },
		{ name = "empty project name", response = { projectName = "" } },
		{ name = "numeric project name", response = { projectName = 123 } },
		{ name = "invalid response type", response = "invalid" },
	}

	for _, case in ipairs(invalid_responses) do
		it(
			"returns nil for " .. case.name,
			async(function()
				local tree, module_dir = create_test_method_tree()

				local resolver = ProjectNameResolver({
					schedule = sync_schedule,
					client_provider = function()
						return {
							request = function(_, _, _, callback)
								callback(nil, case.response)
								return true, 1
							end,
						}
					end,
				})

				eq(nil, resolver.resolve(tree, module_dir))
			end)
		)
	end

	it(
		"returns nil when the LSP client provider throws an error",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				client_provider = function()
					error("No JDTLS client found")
				end,
			})

			eq(nil, resolver.resolve(tree, module_dir))
		end)
	)

	it(
		"returns nil when the LSP client provider returns no client",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local provider_count = 0
			local schedule_count = 0
			local timeout_count = 0

			local resolver = ProjectNameResolver({
				client_provider = function()
					provider_count = provider_count + 1
					return nil
				end,

				schedule = function(fn)
					schedule_count = schedule_count + 1
					fn()
				end,

				defer_fn = function()
					timeout_count = timeout_count + 1
				end,
			})

			eq(nil, resolver.resolve(tree, module_dir))
			eq(1, provider_count)
			eq(0, schedule_count)
			eq(0, timeout_count)
		end)
	)

	it(
		"returns nil and cancels the LSP request when the timeout expires",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local cancelled_request_id
			local captured_timeout
			local timeout_callback

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				timeout_ms = 100,

				defer_fn = function(callback, timeout)
					captured_timeout = timeout
					timeout_callback = callback
				end,

				client_provider = function()
					return {
						request = function()
							return true, 42
						end,

						cancel_request = function(_, request_id)
							cancelled_request_id = request_id
							return true
						end,
					}
				end,
			})

			local nio = require("nio")
			local completed = false
			local result
			local task_error

			local task = nio.run(function()
				return resolver.resolve(tree, module_dir)
			end, function(success, value)
				completed = true

				if success then
					result = value
				else
					task_error = value
				end
			end)

			if not timeout_callback then
				task.cancel()
				error("Resolver did not register a timeout callback")
			end

			timeout_callback()

			eq(nil, task_error)
			eq(true, completed)
			eq(nil, result)
			eq(100, captured_timeout)
			eq(42, cancelled_request_id)
		end)
	)

	it(
		"ignores late LSP responses after the request has timed out",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local response_callback
			local timeout_callback
			local cancellation_count = 0
			local completion_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				timeout_ms = 100,

				defer_fn = function(callback)
					timeout_callback = callback
				end,

				client_provider = function()
					return {
						request = function(_, _, _, callback)
							response_callback = callback
							return true, 42
						end,

						cancel_request = function(_, request_id)
							eq(42, request_id)
							cancellation_count = cancellation_count + 1
							return true
						end,
					}
				end,
			})

			local nio = require("nio")
			local result
			local task_error

			local task = nio.run(function()
				return resolver.resolve(tree, module_dir)
			end, function(success, value)
				completion_count = completion_count + 1

				if success then
					result = value
				else
					task_error = value
				end
			end)

			if not timeout_callback or not response_callback then
				task.cancel()
				error("Resolver did not register the required callbacks")
			end

			-- Trigger the timeout before the LSP response arrives.
			timeout_callback()

			eq(nil, task_error)
			eq(nil, result)
			eq(1, completion_count)
			eq(1, cancellation_count)

			-- Simulate a delayed successful LSP response.
			response_callback(nil, {
				projectName = "com.example-inventory-service",
			})

			eq(nil, task_error)
			eq(nil, result)
			eq(1, completion_count)
			eq(1, cancellation_count)
		end)
	)

	it(
		"ignores the timeout after a successful LSP response",
		async(function()
			local tree, module_dir = create_test_method_tree()

			local response_callback
			local timeout_callback
			local cancellation_count = 0
			local completion_count = 0

			local resolver = ProjectNameResolver({
				schedule = sync_schedule,
				timeout_ms = 100,

				defer_fn = function(callback)
					timeout_callback = callback
				end,

				client_provider = function()
					return {
						request = function(_, _, _, callback)
							response_callback = callback
							return true, 42
						end,

						cancel_request = function()
							cancellation_count = cancellation_count + 1
							return true
						end,
					}
				end,
			})

			local nio = require("nio")
			local result
			local task_error

			local task = nio.run(function()
				return resolver.resolve(tree, module_dir)
			end, function(success, value)
				completion_count = completion_count + 1

				if success then
					result = value
				else
					task_error = value
				end
			end)

			if not timeout_callback or not response_callback then
				task.cancel()
				error("Resolver did not register the required callbacks")
			end

			-- Simulate a successful LSP response before the timeout.
			response_callback(nil, {
				projectName = "com.example-inventory-service",
			})

			eq(nil, task_error)
			eq("com.example-inventory-service", result)
			eq(1, completion_count)
			eq(0, cancellation_count)

			-- Trigger the timeout after the resolver has completed.
			timeout_callback()

			eq(nil, task_error)
			eq("com.example-inventory-service", result)
			eq(1, completion_count)
			eq(0, cancellation_count)
		end)
	)
end)
