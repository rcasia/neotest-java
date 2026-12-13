local Path = require("neotest-java.model.path")
local logger = require("neotest-java.logger")
local nio = require("nio")

--- @class neotest-java.ProjectNameResolver
--- @field resolve fun(tree: neotest.Tree, module_dir: neotest-java.Path): string | nil

---@diagnostic disable: undefined-doc-name
--- @class neotest-java.ProjectNameResolverDeps
--- @field client_provider fun(cwd: neotest-java.Path): vim.lsp.Client | nil
--- @field schedule? fun(fn: fun())
--- @field timeout_ms? integer
--- @field defer_fn? fun(fn: fun(), timeout: integer)

--- @param path neotest-java.Path
--- @return string
local function normalize_absolute_path(path)
	return vim.fs.normalize(vim.fn.fnamemodify(path:to_unix_string(), ":p"))
end

--- @param filepath neotest-java.Path
--- @param module_dir neotest-java.Path
--- @return boolean
local function belongs_to_module(filepath, module_dir)
	local file = normalize_absolute_path(filepath)
	local directory = normalize_absolute_path(module_dir)

	local prefix = directory:gsub("/+$", "") .. "/"

	return file:sub(1, #prefix) == prefix
end

--- @param tree neotest.Tree
--- @param module_dir neotest-java.Path
--- @return neotest.Position | nil
local function find_named_position(tree, module_dir)
	local position = tree:data()

	if position.name_range and belongs_to_module(Path(position.path), module_dir) then
		return position
	end

	for _, child in ipairs(tree:children()) do
		local named_position = find_named_position(child, module_dir)

		if named_position then
			return named_position
		end
	end

	return nil
end

--- @param deps neotest-java.ProjectNameResolverDeps
--- @return neotest-java.ProjectNameResolver
local ProjectNameResolver = function(deps)
	local schedule = deps.schedule or vim.schedule
	local defer_fn = deps.defer_fn or vim.defer_fn
	local timeout_ms = deps.timeout_ms or 10000

	return {
		resolve = function(tree, module_dir)
			local position = find_named_position(tree, module_dir)

			if not position then
				return nil
			end

			local filepath = Path(position.path)

			local ok, client = pcall(deps.client_provider, module_dir)

			if not ok then
				logger.warn("Failed to get JDTLS client: " .. tostring(client))
				return nil
			end

			if not client then
				logger.warn("No JDTLS client available for project name resolution")
				return nil
			end

			local cmd = {
				command = "vscode.java.resolveElementAtSelection",
				arguments = {
					vim.uri_from_fname(filepath:to_string()),
					position.name_range[1],
					position.name_utf16_col or position.name_range[2],
				},
			}

			local result_future = nio.control.future()
			local completed = false

			local function complete(result)
				if completed then
					return
				end

				completed = true
				result_future.set(result)
			end

			schedule(function()
				local request_ok, requested, request_id = pcall(
					client.request,
					client,
					"workspace/executeCommand",
					cmd,
					function(err, res)
						if completed then
							return
						end

						if err then
							logger.warn("Failed to resolve JDTLS project name: " .. vim.inspect(err))
							complete(false)
							return
						end

						complete(res or false)
					end
				)

				if not request_ok then
					logger.warn("Failed to send JDTLS project name request: " .. tostring(requested))
					complete(false)
					return
				end

				if not requested then
					complete(false)
					return
				end

				if completed then
					return
				end

				defer_fn(function()
					if completed then
						return
					end

					completed = true

					logger.warn(string.format("JDTLS project name resolution timed out after %dms", timeout_ms))

					if request_id then
						local cancel_ok, cancel_err = pcall(client.cancel_request, client, request_id)

						if not cancel_ok then
							logger.warn("Failed to cancel JDTLS request: " .. tostring(cancel_err))
						end
					end

					result_future.set(false)
				end, timeout_ms)
			end)

			local result = result_future.wait()

			if type(result) ~= "table" then
				return nil
			end

			local project_name = result.projectName

			if type(project_name) ~= "string" or project_name == "" then
				return nil
			end

			return project_name
		end,
	}
end

return ProjectNameResolver
