# =============================================================================
# 92_opt_docs.cmake — 可选文档（Doxygen + graphviz 为主，clang-doc 双后端可同时启用）
# 分层: opt（可选，手动开启）
# 独立: 是
# 下游: 10_core_setup.cmake（自注册 finish 钩子 cxx_register_docs_targets）
# 启用: cmake .. -DCXX_ENABLE_DOCS=ON
#       [-DCXX_DOC_CLANGDOC=OFF] [-DCXX_DOC_DOXYGEN=OFF]
# 目标: docs（聚合）| docs-clangdoc（LLVM clang-doc）| docs-doxygen（含 graphviz 调用图）
# 依赖: doxygen 与 graphviz(dot) 在 00_core_deps.cmake 依赖检测阶段为必选（排 bqlog 后）
# =============================================================================

include_guard(GLOBAL)

option(CXX_ENABLE_DOCS "Generate API docs targets (clang-doc / Doxygen)" OFF)
option(CXX_DOC_CLANGDOC "clang-doc backend (LLVM, reads compile_commands.json)" ON)
option(CXX_DOC_DOXYGEN "Doxygen backend (docs/Doxyfile.in)" ON)
set(CXX_DOC_VERSION "test" CACHE STRING "Doxygen 输出版本标签：test | release")
set_property(CACHE CXX_DOC_VERSION PROPERTY STRINGS test release)
set(CXX_DOC_CLANGDOC_BUILD_TARGETS "" CACHE STRING
    "Targets built before clang-doc so C++ module .modmap files exist")
set(CXX_DOC_CLANGDOC_SOURCES "" CACHE STRING
    "Project sources processed by clang-doc; empty means every compile_commands TU")

# -----------------------------------------------------------------------------
# cxx_register_docs_targets()
# 作用：CXX_ENABLE_DOCS=ON 时注册 docs / docs-clangdoc / docs-doxygen。
# -----------------------------------------------------------------------------
function(cxx_register_docs_targets)
  if(NOT CXX_ENABLE_DOCS)
    return()
  endif()

  set(_docs_deps "")

  # ---- clang-doc（LLVM 自带，消费 compile_commands.json）----
  if(CXX_DOC_CLANGDOC)
    set(_paths)
    if(CXX_LLVM_BIN)
      list(APPEND _paths "${CXX_LLVM_BIN}")
    endif()
    find_program(_clang_doc NAMES clang-doc PATHS ${_paths} NO_DEFAULT_PATH)
    if(NOT _clang_doc)
      find_program(_clang_doc clang-doc)
    endif()
    # C++ 模块的 .modmap 是 Ninja 构建副产物。docs-clangdoc 必须先构建调用方
    # 登记的目标，否则 clang-doc 会读到 compile_commands 但无法加载 import std。
    if(_clang_doc)
      if(CXX_DOC_CLANGDOC_SOURCES)
        # CMake 模块编译会额外写入扫描 .bmi 条目；clang-doc 只需要正常 .o 条目。
        find_program(_clangdoc_python NAMES python3 REQUIRED)
        set(_clangdoc_tooling_dir "${CMAKE_BINARY_DIR}/docs/clang-doc-tooling")
        set(_clangdoc_db "${_clangdoc_tooling_dir}/compile_commands.json")
        add_custom_target(docs-clangdoc-db
          COMMAND "${CMAKE_COMMAND}" -E make_directory "${_clangdoc_tooling_dir}"
          COMMAND "${_clangdoc_python}"
            "${CMAKE_SOURCE_DIR}/cmake/filter_clang_doc_compile_commands.py"
            "${CMAKE_BINARY_DIR}/compile_commands.json"
            "${_clangdoc_db}"
            ${CXX_DOC_CLANGDOC_BUILD_TARGETS}
            --
            ${CXX_DOC_CLANGDOC_SOURCES}
          DEPENDS ${CXX_DOC_CLANGDOC_BUILD_TARGETS}
            "${CMAKE_BINARY_DIR}/compile_commands.json"
          COMMENT "filtering compile_commands.json for clang-doc"
          VERBATIM)
        add_custom_target(docs-clangdoc
          COMMAND "${CMAKE_COMMAND}" -E remove_directory
            "${CMAKE_BINARY_DIR}/docs/clang-doc"
          COMMAND "${_clang_doc}" --format=html -p "${_clangdoc_tooling_dir}"
            "--output=${CMAKE_BINARY_DIR}/docs/clang-doc"
            ${CXX_DOC_CLANGDOC_SOURCES}
          DEPENDS docs-clangdoc-db
          COMMENT "clang-doc → ${CMAKE_BINARY_DIR}/docs/clang-doc"
          VERBATIM)
      else()
        # 无模块的普通模板仍可按 all-TUs 模式处理完整数据库。
        set(_clangdoc_mode_args --executor=all-TUs --format=html)
        set(_clangdoc_inputs "${CMAKE_BINARY_DIR}/compile_commands.json")
        add_custom_target(docs-clangdoc
          COMMAND "${CMAKE_COMMAND}" -E remove_directory
            "${CMAKE_BINARY_DIR}/docs/clang-doc"
          COMMAND "${_clang_doc}" ${_clangdoc_mode_args}
            "--output=${CMAKE_BINARY_DIR}/docs/clang-doc"
            ${_clangdoc_inputs}
          DEPENDS ${CXX_DOC_CLANGDOC_BUILD_TARGETS}
          WORKING_DIRECTORY "${CMAKE_BINARY_DIR}"
          COMMENT "clang-doc → ${CMAKE_BINARY_DIR}/docs/clang-doc"
          VERBATIM)
      endif()
      list(APPEND _docs_deps docs-clangdoc)
      cxx_msg(grass "docs-clangdoc target (LLVM clang-doc)")
    else()
      cxx_msg(yellow "clang-doc skipped (brew install llvm)")
    endif()
  endif()

  # ---- Doxygen + graphviz(dot)（docs/Doxyfile.in；doxygen/dot 已在依赖检测中强制）----
  if(CXX_DOC_DOXYGEN)
    find_package(Doxygen QUIET)   # 复用依赖检测阶段的缓存结果，本函数作用域内重新展开变量
    set(_doxy_in "${CMAKE_SOURCE_DIR}/docs/Doxyfile.in")
    set(_doxy_out "${CMAKE_BINARY_DIR}/docs/Doxyfile")
    set(_doxy_html "${CMAKE_BINARY_DIR}/docs/doxygen/${CXX_DOC_VERSION}/html")
    if(DOXYGEN_EXECUTABLE AND EXISTS "${_doxy_in}")
      file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/docs")
      # Doxyfile 的 DOT_PATH 需要 dot 所在目录（依赖检测已保证 graphviz 存在）
      if(CXX_DOT_PATH)
        get_filename_component(DOXYGEN_DOT_PATH "${CXX_DOT_PATH}" DIRECTORY)
      else()
        find_program(DOXYGEN_DOT_PATH dot)
        get_filename_component(DOXYGEN_DOT_PATH "${DOXYGEN_DOT_PATH}" DIRECTORY)
      endif()
      configure_file("${_doxy_in}" "${_doxy_out}" @ONLY)
      add_custom_target(docs-doxygen
        COMMAND "${CMAKE_COMMAND}" -E remove_directory
          "${CMAKE_BINARY_DIR}/docs/doxygen/${CXX_DOC_VERSION}"
        COMMAND "${CMAKE_COMMAND}" -E make_directory
          "${CMAKE_BINARY_DIR}/docs/doxygen/${CXX_DOC_VERSION}"
        COMMAND "${DOXYGEN_EXECUTABLE}" "${_doxy_out}"
        WORKING_DIRECTORY "${CMAKE_BINARY_DIR}/docs"
        COMMENT "Doxygen → ${_doxy_html}"
        VERBATIM)
      list(APPEND _docs_deps docs-doxygen)
      cxx_msg(grass "docs-doxygen target (Doxygen + graphviz dot)")
    else()
      cxx_msg(yellow "Doxygen skipped (need docs/Doxyfile.in)")
    endif()

    # ---- graphviz 模块依赖流程图（docs/graphviz/architecture.dot）----
    set(_graphviz_in "${CMAKE_SOURCE_DIR}/docs/graphviz/architecture.dot")
    if(CXX_DOT_PATH AND EXISTS "${_graphviz_in}")
      add_custom_target(docs-graphviz
        COMMAND "${CMAKE_COMMAND}" -E make_directory
          "${CMAKE_BINARY_DIR}/docs/graphviz"
        COMMAND "${CXX_DOT_PATH}" -Tsvg
          -o "${CMAKE_BINARY_DIR}/docs/graphviz/architecture.svg"
          "${_graphviz_in}"
        COMMAND "${CXX_DOT_PATH}" -Tpng
          -o "${CMAKE_BINARY_DIR}/docs/graphviz/architecture.png"
          "${_graphviz_in}"
        COMMENT "graphviz dot → architecture.svg/png"
        VERBATIM)
      list(APPEND _docs_deps docs-graphviz)
      cxx_msg(grass "docs-graphviz target (module architecture flowchart)")
    else()
      cxx_msg(yellow "docs-graphviz skipped (need graphviz dot + docs/graphviz/architecture.dot)")
    endif()
  endif()

  # ---- 聚合目标 docs ----
  if(_docs_deps)
    add_custom_target(docs DEPENDS ${_docs_deps}
      COMMENT "Generate API docs: ${_docs_deps}")
    cxx_msg(grass "docs target → ${_docs_deps}")
  else()
    cxx_msg(yellow "docs: no backend available (clang-doc / doxygen)")
  endif()
endfunction()

cxx_register_finish_hook(cxx_register_docs_targets)
