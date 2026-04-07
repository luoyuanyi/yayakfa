-- ============================================================================
-- 递归查找 ManagerCode（向上遍历组织层级直到找到非空 ManagerCode）
-- 支持批量员工编码查询
-- ============================================================================

-- ============================================================================
-- 方案一：使用递归 CTE（推荐）
-- 假设 Empn_OrganizationInformation 表中存在 ParentExternalID 字段
-- 用于表示上级组织关系
-- ============================================================================

-- 批量员工编码输入表
DECLARE @EmployeeCodes TABLE (EmployeeCode VARCHAR(20));
INSERT INTO @EmployeeCodes (EmployeeCode)
VALUES ('342093'), ('342094'), ('342095');  -- 按需添加更多员工编码

;WITH
-- Step 1: 获取每个员工的初始组织信息（取最新一条有效记录）
EmployeeOrg AS (
    SELECT
        ors.EmployeeCode,
        oi.ExternalID,
        oi.ManagerCode,
        oi.ResponsibleLeaderCode,
        oi.ParentExternalID,
        ROW_NUMBER() OVER (PARTITION BY ors.EmployeeCode ORDER BY ors.ID DESC) AS rn
    FROM Empn_OfficeRelationship ors WITH(NOLOCK)
    INNER JOIN Empn_OrganizationInformation oi WITH(NOLOCK)
        ON ors.ExternalOrganizationID = oi.ExternalID
    WHERE ors.Main = 1
      AND ors.DelFlag = 0
      AND oi.DelFlag = 0
      AND ors.EndDate > GETDATE()
      AND ors.EmployeeCode IN (SELECT EmployeeCode FROM @EmployeeCodes)
),

-- Step 2: 递归向上查找 ManagerCode
RecursiveManager AS (
    -- 锚点：员工的直属组织（取 rn=1 即最新记录）
    SELECT
        eo.EmployeeCode,
        eo.ExternalID,
        eo.ManagerCode,
        eo.ResponsibleLeaderCode,
        eo.ParentExternalID,
        0 AS Depth
    FROM EmployeeOrg eo
    WHERE eo.rn = 1

    UNION ALL

    -- 递归：当 ManagerCode 为空时，沿 ParentExternalID 向上查找
    SELECT
        rm.EmployeeCode,
        parent.ExternalID,
        parent.ManagerCode,
        parent.ResponsibleLeaderCode,
        parent.ParentExternalID,
        rm.Depth + 1
    FROM RecursiveManager rm
    INNER JOIN Empn_OrganizationInformation parent WITH(NOLOCK)
        ON rm.ParentExternalID = parent.ExternalID
    WHERE (rm.ManagerCode IS NULL OR rm.ManagerCode = '')
      AND parent.DelFlag = 0
      AND rm.Depth < 20  -- 防止无限递归
)

-- Step 3: 取每个员工找到的第一个非空 ManagerCode
SELECT
    rm.EmployeeCode,
    rm.ManagerCode,
    rm.ResponsibleLeaderCode,
    rm.Depth
FROM RecursiveManager rm
WHERE rm.ManagerCode IS NOT NULL
  AND rm.ManagerCode <> ''
  AND rm.Depth = (
      SELECT MIN(sub.Depth)
      FROM RecursiveManager sub
      WHERE sub.EmployeeCode = rm.EmployeeCode
        AND sub.ManagerCode IS NOT NULL
        AND sub.ManagerCode <> ''
  )
ORDER BY rm.EmployeeCode;


-- ============================================================================
-- 方案二：使用 CROSS APPLY + 递归 CTE（封装为内联表值函数）
-- 适用于需要在其他查询中复用的场景
-- ============================================================================

-- 创建内联表值函数
-- CREATE OR ALTER FUNCTION dbo.fn_GetEffectiveManager
-- (
--     @ExternalOrganizationID NVARCHAR(50)
-- )
-- RETURNS TABLE
-- AS
-- RETURN
-- (
--     WITH OrgHierarchy AS (
--         SELECT
--             oi.ExternalID,
--             oi.ManagerCode,
--             oi.ResponsibleLeaderCode,
--             oi.ParentExternalID,
--             0 AS Depth
--         FROM Empn_OrganizationInformation oi WITH(NOLOCK)
--         WHERE oi.ExternalID = @ExternalOrganizationID
--           AND oi.DelFlag = 0
--
--         UNION ALL
--
--         SELECT
--             parent.ExternalID,
--             parent.ManagerCode,
--             parent.ResponsibleLeaderCode,
--             parent.ParentExternalID,
--             oh.Depth + 1
--         FROM OrgHierarchy oh
--         INNER JOIN Empn_OrganizationInformation parent WITH(NOLOCK)
--             ON oh.ParentExternalID = parent.ExternalID
--         WHERE (oh.ManagerCode IS NULL OR oh.ManagerCode = '')
--           AND parent.DelFlag = 0
--           AND oh.Depth < 20
--     )
--     SELECT TOP 1 ManagerCode, ResponsibleLeaderCode, Depth
--     FROM OrgHierarchy
--     WHERE ManagerCode IS NOT NULL AND ManagerCode <> ''
--     ORDER BY Depth ASC
-- );

-- 使用 CROSS APPLY 批量查询（需先创建上面的函数）
-- SELECT
--     ors.EmployeeCode,
--     mgr.ManagerCode,
--     mgr.ResponsibleLeaderCode,
--     mgr.Depth
-- FROM (
--     SELECT
--         ors.EmployeeCode,
--         ors.ExternalOrganizationID,
--         ROW_NUMBER() OVER (PARTITION BY ors.EmployeeCode ORDER BY ors.ID DESC) AS rn
--     FROM Empn_OfficeRelationship ors WITH(NOLOCK)
--     WHERE ors.Main = 1
--       AND ors.DelFlag = 0
--       AND ors.EndDate > GETDATE()
--       AND ors.EmployeeCode IN ('342093', '342094', '342095')
-- ) ors
-- CROSS APPLY dbo.fn_GetEffectiveManager(ors.ExternalOrganizationID) mgr
-- WHERE ors.rn = 1
-- ORDER BY ors.EmployeeCode;
