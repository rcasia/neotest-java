local _ = require("vim.treesitter") -- NOTE: needed for loading treesitter upfront for the tests

local assertions = require("tests.assertions")
local async = require("tests.async_helpers").async
local neotest_file = require("neotest.lib.file")

local eq = assertions.eq
local PositionsDiscoverer = require("neotest-java.core.positions_discoverer")

-- Helper function to remove 'ref' field from tree structure for comparison
local function remove_ref_field(tbl)
	if type(tbl) ~= "table" then
		return tbl
	end
	local result = {}
	for k, v in pairs(tbl) do
		if k ~= "ref" then
			if type(v) == "table" then
				result[k] = remove_ref_field(v)
			else
				result[k] = v
			end
		end
	end
	return result
end

describe("PositionsDiscoverer", function()
	local tmp_files
	--- @type neotest-java.PositionsDiscoverer
	local positions_discoverer
	local original_read

	before_each(function()
		tmp_files = {}
		positions_discoverer = PositionsDiscoverer({
			method_id_resolver = {
				resolve_complete_method_id = function(_, method_id)
					return method_id
				end,
			},
		})
		original_read = neotest_file.read
		neotest_file.read = function(file_path)
			local f = io.open(file_path, "r")
			if not f then
				error("Could not open file: " .. tostring(file_path))
			end
			local content = f:read("*a")
			f:close()
			return content
		end
	end)

	after_each(function()
		neotest_file.read = original_read
		-- clear temporary files
		for _, file in ipairs(tmp_files) do
			os.remove(file)
		end
	end)

	---@param content string
	---@return string filename
	local function create_tmp_javafile(content)
		local tmp_file = os.tmpname() .. ".java"
		table.insert(tmp_files, tmp_file)
		local file = assert(io.open(tmp_file, "w"))
		file:write(content)
		file:close()
		return tmp_file
	end

	it(
		"method FQN with inner classes",
		async(function()
			local file_path = create_tmp_javafile([[
    package com.example;

    class Outer {
      class Inner {
        @Test
        void simpleTestMethod() {}
      }
    }
  ]])

			--- @type neotest.Tree
			local result = assert(positions_discoverer.discover_positions(file_path))

			eq({
				{
					id = file_path,
					name = file_path:gsub(".*/", ""):gsub(".*\\", ""),
					path = file_path,
					range = { 0, 4, 8, 2 },
					type = "file",
				},
				{
					{
						id = "com.example.Outer",
						name = "Outer",
						path = file_path,
						range = { 2, 4, 7, 5 },
						name_range = { 2, 10, 2, 15 },
						name_utf16_col = 10,
						type = "namespace",
					},
					{
						{
							id = "com.example.Outer$Inner",
							name = "Inner",
							path = file_path,
							range = { 3, 6, 6, 7 },
							name_range = { 3, 12, 3, 17 },
							name_utf16_col = 12,
							type = "namespace",
						},
						{
							{
								id = "com.example.Outer$Inner#simpleTestMethod()",
								name = "simpleTestMethod",
								path = file_path,
								range = { 4, 8, 5, 34 },
								name_range = { 5, 13, 5, 29 },
								name_utf16_col = 13,
								type = "test",
							},
						},
					},
				},
			}, remove_ref_field(result:to_list()))
		end)
	)

	it(
		"should discover simple test method",
		async(function()
			-- given
			local file_path = create_tmp_javafile([[
class Test {

  @Test
  public void simpleTestMethod() {
    assertThat(1).isEqualTo(1);
  }

	public void notATestMethod() {
		assertThat(1).isEqualTo(1);
	}

}
		]])

			-- when
			--- @type neotest.Tree
			local actual = assert(positions_discoverer.discover_positions(file_path))

			-- then
			local actual_list = actual:to_list()

			eq("simpleTestMethod", actual_list[2][2][1].name)

			eq(1, #actual:children()[1]:children())
		end)
	)

	it(
		"should discover two simple test method",
		async(function()
			-- given
			local file_path = create_tmp_javafile([[
class Test {

  @Test
  public void firstTestMethod() {
    assertThat(1).isEqualTo(1);
  }

  @Test
  public void secondTestMethod() {
    assertThat(1).isEqualTo(1);
  }

}
		]])

			-- when
			--- @type neotest.Tree
			local actual = assert(positions_discoverer.discover_positions(file_path))

			-- then
			local actual_list = actual:to_list()

			eq({
				{
					id = file_path,
					name = file_path:gsub(".*/", ""):gsub(".*\\", ""),
					path = file_path,
					range = { 0, 0, 13, 2 },
					type = "file",
				},
				{
					{
						id = "Test",
						name = "Test",
						path = file_path,
						range = { 0, 0, 12, 1 },
						name_range = { 0, 6, 0, 10 },
						name_utf16_col = 6,
						type = "namespace",
					},
					{
						{
							id = "Test#firstTestMethod()",
							name = "firstTestMethod",
							path = file_path,
							range = { 2, 2, 5, 3 },
							name_range = { 3, 14, 3, 29 },
							name_utf16_col = 14,
							type = "test",
						},
					},
					{
						{
							id = "Test#secondTestMethod()",
							name = "secondTestMethod",
							path = file_path,
							range = { 7, 2, 10, 3 },
							name_range = { 8, 14, 8, 30 },
							name_utf16_col = 14,
							type = "test",
						},
					},
				},
			}, remove_ref_field(actual_list))
		end)
	)

	it(
		"should discover nested tests",
		async(function()
			local file_path = create_tmp_javafile([[
public class SomeTest {
    public static class SomeNestedTest {
        public static class AnotherNestedTest {
            @Test
            public void someTest() {
                assertEquals(1 + 1, 2);
            }
        }

        @Test
        public void oneMoreOuterTest() {
            assertEquals(1 + 1, 2);
        }
    }
}
		]])

			-- when
			--- @type neotest.Tree
			local actual = assert(positions_discoverer.discover_positions(file_path))

			eq({
				{
					id = file_path,
					name = file_path:gsub(".*/", ""):gsub(".*\\", ""),
					path = file_path,
					range = { 0, 0, 15, 2 },
					type = "file",
				},
				{
					{
						id = "SomeTest",
						name = "SomeTest",
						path = file_path,
						range = { 0, 0, 14, 1 },
						name_range = { 0, 13, 0, 21 },
						name_utf16_col = 13,
						type = "namespace",
					},
					{
						{
							id = "SomeTest$SomeNestedTest",
							name = "SomeNestedTest",
							path = file_path,
							range = { 1, 4, 13, 5 },
							name_range = { 1, 24, 1, 38 },
							name_utf16_col = 24,
							type = "namespace",
						},
						{
							{
								id = "SomeTest$SomeNestedTest$AnotherNestedTest",
								name = "AnotherNestedTest",
								path = file_path,
								range = { 2, 8, 7, 9 },
								name_range = { 2, 28, 2, 45 },
								name_utf16_col = 28,
								type = "namespace",
							},
							{
								{
									id = "SomeTest$SomeNestedTest$AnotherNestedTest#someTest()",
									name = "someTest",
									path = file_path,
									range = { 3, 12, 6, 13 },
									name_range = { 4, 24, 4, 32 },
									name_utf16_col = 24,
									type = "test",
								},
							},
						},
						{
							{
								id = "SomeTest$SomeNestedTest#oneMoreOuterTest()",
								name = "oneMoreOuterTest",
								path = file_path,
								range = { 9, 8, 12, 9 },
								name_range = { 10, 20, 10, 36 },
								name_utf16_col = 20,
								type = "test",
							},
						},
					},
				},
			}, remove_ref_field(actual:to_list()))
		end)
	)
	it(
		"preserves the test method name range for LSP resolution",
		async(function()
			local file_path = create_tmp_javafile([[
class ExampleTest {
  @Test
  void shouldNotFail() {}
}
]])

			local tree = assert(positions_discoverer.discover_positions(file_path))

			local namespace = tree:children()[1]
			local test = namespace:children()[1]

			eq("shouldNotFail", test:data().name)
			eq({ 2, 7, 2, 20 }, test:data().name_range)
		end)
	)

	it(
		"preserves the UTF-16 column for test methods with Unicode prefixes",
		async(function()
			local file_path = create_tmp_javafile([[
class ExampleTest {
  @Test /* Türkçe 😀 */ void myTest() {}
}
]])

			local tree = assert(positions_discoverer.discover_positions(file_path))

			local namespace = tree:children()[1]
			local test = namespace:children()[1]
			local position = test:data()

			eq("myTest", position.name)
			eq({ 1, 33, 1, 39 }, position.name_range)
			eq(29, position.name_utf16_col)
		end)
	)
end)
