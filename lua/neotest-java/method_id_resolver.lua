--- javap prints the parameter types of a method with their type arguments, for example
--- `java.lang.String, java.util.Map<java.lang.String, java.lang.Object>`. JUnit loads each parameter type of a
--- `--select-method` selector with `Class.forName`, so the type arguments have to be removed (and their commas with them,
--- or the list is split in the wrong places).
--- @param params string
--- @return string
local function erase_generics(params)
	local previous
	repeat
		previous = params
		params = params:gsub("<[^<>]*>", "")
	until params == previous
	return params
end

--- @class neotest-java.MethodIdResolver
--- @field public resolve_complete_method_id fun(classname: string, method_id: string, module_dir: neotest-java.Path): string
--- @class neotest-java.MethodIdResolver.Dependencies
--- @field classpath_provider neotest-java.ClasspathProvider
--- @field command_executor neotest-java.CommandExecutor
--- @field binaries neotest-java.LspBinaries
--- @field platform? fun(feature: string): boolean Defaults to vim.fn.has. Inject in tests to exercise platform-specific branches.
--- @param deps neotest-java.MethodIdResolver.Dependencies
--- @return neotest-java.MethodIdResolver
local MethodIdResolver = function(deps)
	local classpaths = {}
	local javap_paths = {}
	local platform = deps.platform or function(feature)
		return vim.fn.has(feature) == 1
	end
	--- @type neotest-java.MethodIdResolver
	return {
		resolve_complete_method_id = function(classname, method_id, module_dir)
			if not javap_paths[module_dir:to_string()] then
				javap_paths[module_dir:to_string()] = deps.binaries.javap(module_dir)
			end
			local javap_path = javap_paths[module_dir:to_string()]
			if not classpaths[module_dir:to_string()] then
				-- tostring coerces both Classpath structs and plain strings
				-- returned by custom providers.
				classpaths[module_dir:to_string()] = tostring(deps.classpath_provider.get_classpath(module_dir))
			end
			local classpath = classpaths[module_dir:to_string()]

			local result
			if platform("win32") then
				-- On Windows, run javap directly to avoid cmd.exe command-parsing and quote-stripping issues
				result = deps.command_executor.execute_command(javap_path:to_string(), { "-cp", classpath, classname })
			else
				result = deps.command_executor.execute_command(
					"bash",
					{ "-c", javap_path:to_string() .. " -cp '" .. classpath .. "' '" .. classname .. "'" }
				)
			end

			assert(
				result.exit_code == 0,
				"Failed to execute javap to resolve method id. Exit code: "
					.. tostring(result.exit_code)
					.. ". Stderr: "
					.. tostring(result.stderr)
					.. " Class: "
					.. tostring(classname)
					.. " CP: "
					.. tostring(classpath)
			)

			assert(
				result.stdout and result.stdout:len() > 0,
				"javap returned empty output when resolving method id. Exit code: "
					.. tostring(result.exit_code)
					.. ". Stderr: "
					.. tostring(result.stderr)
					.. " Class: "
					.. tostring(classname)
					.. " CP: "
					.. tostring(classpath)
			)

			local pattern = "%s*([%w%.$<>_]+)%s+([%w_]+)%s*%(([^)]*)%)"
			local filtered_result = vim.iter(result.stdout:gmatch(pattern))
				:map(function(return_type, name, params)
					return { return_type = return_type, name = name, params = params }
				end)
				:filter(function(entry)
					return entry.name == method_id
				end)
				:totable()

			if #filtered_result == 0 then
				return method_id .. "()"
			end
			return ("%s(%s)"):format(filtered_result[1].name, erase_generics(filtered_result[1].params))
		end,
	}
end
return MethodIdResolver
